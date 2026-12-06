# 12 — Vector para iOS: de la 0.2 a la web entera, empezando por el GPS

**Escrito el 2026-12-06**, con la app en la 0.2.0 (inicio, bitácora, detalle de un vuelo y
cuenta, en el iPhone de Federico desde Xcode). Como los demás planes, es un plan y no un
backlog: antes de dar algo por pendiente, mirá el código.

## Por qué el GPS va primero

Es lo único que la web **no puede hacer bien** y una app sí:

- **Segundo plano.** Un navegador no le da el GPS a una página que no está a la vista. Por eso
  Volar pide Wake Lock y graba sólo con la pantalla prendida (`lib/track-vuelo.ts`). Con la
  pantalla prendida en cabina se va la batería, y si iOS cierra Safari se corta el track y el
  vuelo compartido.
- **La pantalla bloqueada.** Con una Live Activity, el tiempo de vuelo, el próximo punto y
  "te están mirando" quedan en la pantalla bloqueada y en la Dynamic Island, sin abrir nada.
- **El resto** (bitácora, aeródromos, plan de vuelo, la red) ya anda en la web instalada.
  Llevarlo a la app mejora la experiencia, pero no destraba nada.

## La regla de los cálculos

Hasta acá valió **"la app no repite cálculos de la web"**: el inicio lo arma `lib/inicio.ts`
y la app lo pide a `/api/app/inicio`. Así sigue para todo lo que se puede pedir con red.

**La excepción es lo que tiene que correr en el teléfono sin red y en segundo plano**:
- el raleo del track;
- detectar despegue y aterrizaje (`movimientosDelTrack`);
- el aviso de espacios aéreos (`lib/aviso-espacios.ts`);
- los cronómetros;
- el próximo punto de la ruta.

Eso se porta a Swift **con los mismos casos de test** que tiene en TS, copiados a XCTest. Un
cambio en uno de esos `.ts` avisa en su encabezado que tiene gemelo en
`apps/ios/Vector/Vuelo/`.

Lo regulatorio (¿puedo volar hoy?, la PCA, los vencimientos) **no se porta nunca**
(invariante 6): se pide a la web.

## Cómo habla la app con los servidores

- **El backend directo** (`api.vectoraero.ar`, sin `/api`) para lo que ya existe con token:
  vuelos, aviones, perfil y seguimientos (`POST /seguimientos/{id}/posicion`,
  `/sin-plan`, `/activos`, `/terminar`, `/ruta`).
- **La web** (`vectoraero.ar/api/app/*`, con `Authorization: Bearer`) para lo que la web
  calcula: el inicio y lo que vaya apareciendo. Cada ruta nueva se agrega en `apps/web`,
  con el mismo patrón que `app/api/app/inicio/route.ts`.
- **Las rutas públicas** que ya existen, sin sesión: `/api/sin-senal/datos` (aeródromos,
  aerovías y el mapa), `/api/puntos`, `/api/weather`, `/api/trafico`.
- **ANAC, nunca desde un servidor nuestro.** MADHEL y los NOTAM se le piden desde el
  teléfono, con su IP, como hace `fichaDesdeElNavegador`, y con la misma vigencia
  (`lib/anac-vigencia.ts`: MADHEL 24 h, NOTAM 15 min).

## Fase 1 — Volar con el GPS en segundo plano (0.3 → 0.5)

### 0.3.0 — Grabar el vuelo
- `Info.plist`:
  - `UIBackgroundModes: location`;
  - `NSLocationWhenInUseUsageDescription`, que explique para qué: grabar el vuelo y
    compartirlo.
- Un `GrabadorDeVuelo` con `CLLocationUpdate.liveUpdates(.airborne)` y
  `CLBackgroundActivitySession` (iOS 17+). Con eso **alcanza el permiso "mientras se usa"**:
  - iOS sigue mandando posiciones con la app en segundo plano, con el indicador azul;
  - no hace falta pedir "siempre", que asusta y Apple revisa con lupa.
- El mismo raleo que la web: un punto cada 4 s si se movió 15 m, uno por minuto quieto, y
  afuera las lecturas con más de 150 m de error. El formato es `PuntoTrack`: hora, lat, lon,
  ft, kt.
- El track se guarda en un archivo de la app a medida que llega, no en memoria. Si iOS mata
  la app, al volver se sigue el mismo track dentro de los 30 min (`SEGUIR_TRACK_MS`).
- **Al terminar:**
  - GPX con la hoja de compartir;
  - el detector de aterrizaje ofrece «Terminar y registrar» con los aterrizajes contados;
  - **nunca horarios** (Federico: no coinciden con el tacómetro).
- **La pantalla de vuelo, versión mínima:**
  - MapKit con la estela y el avión;
  - GS, rumbo, altitud GPS y el cronómetro de vuelo;
  - "Terminar".
- **Verificación:** en el simulador, con un GPX de un vuelo real cargado como ubicación
  simulada (Xcode → Debug → Simulate Location). Después, un vuelo de verdad con la app en
  segundo plano y el teléfono bloqueado.

### 0.4.0 — Compartir el vuelo
- "Compartir mi vuelo":
  - adoptar un seguimiento activo (`GET /seguimientos/activos`) o crear uno sin plan
    (avión del Hangar, origen, destino, salida, duración sugerida con la TAS);
  - el link `tracker.vectoraero.ar/seguir/<token>` va a la hoja de compartir.
- **La posición:**
  - se manda cada 15 s **también en segundo plano** (`POST /seguimientos/{id}/posicion`;
    el backend ralea a una cada 10 s);
  - sólo la última lectura;
  - un 410 corta.
- **Sin señal:** las posiciones quedan en cola y al volver la red se manda la última (como
  `cola-sin-senal.ts`); el track en el teléfono no pierde nada.
- "2 te están mirando" / "te vieron hace 3 min" sale de la respuesta de `/posicion`.
- **La Live Activity** (ActivityKit) en la pantalla bloqueada y la Dynamic Island:
  - tiempo de vuelo, GS, altitud, quién mira y el destino;
  - se actualiza desde la app mientras corre el GPS.

### 0.5.0 — La pantalla de vuelo completa
- **La ruta:** se escribe con las aerovías, contra `/api/puntos`, o sale de un plan
  (`?plan=`, `lib/plan-al-mapa.ts` del lado web: se pide armada).
- **En vuelo:**
  - el próximo punto, con distancia, rumbo y ETA;
  - "Directo a", con los 6 aeródromos más cercanos.
- **El aviso de espacios aéreos:**
  - proyecta el vuelo 3 min o 5 NM, con histéresis y un margen de 500 ft;
  - vibración (`UINotificationFeedbackGenerator`) y, en segundo plano, una notificación
    local;
  - los polígonos salen del paquete sin señal.
- **Con quién hablás:** la frecuencia de la dependencia en la posición, con `lib/firs.ts`
  armado por la web dentro del paquete.
- **Los demás cronómetros:** el de tramo y el de tanque.
- **El modo noche:** rojo sobre negro.
- **El iPad en horizontal:** el panel fijo a la izquierda, como `PantallaDeVuelo` desde
  1024 px.

## Fase 2 — Sin señal y el Mapa para preparar (0.6 → 0.7)
- **El paquete de datos:** `/api/sin-senal/datos` (741 aeródromos, aerovías, espacios) se
  baja con red, se guarda y se refresca cada 6 h, como el service worker. Sin red, todo lo
  del Mapa sale de ahí.
- **Las capas:** las cartas del AIP como `MKTileOverlay` contra `/api/cartas/…`, guardadas
  para la ruta («Guardar las cartas para volar sin señal»). Las de OSM, sólo las que ya se
  miraron (su política).
- **La tarjeta de la ruta:** tramos, tiempo y combustible con el avión, el mínimo de
  la RAAC 91.151 y las rutas guardadas (`/rutas`).
- **El tráfico cercano** (`/api/trafico`): ayuda, no anticolisión, y lo dice.

## Fase 3 — Registrar vuelo nativo (0.8)
- El formulario de `FlightLogForm`:
  - el del alumno (`VueloAlumnoForm`) para el alumno;
  - el completo para el piloto;
  - con el avión del Hangar y la sugerencia de ADS-B (`SugerenciaAdsb`, sólo los
    aterrizajes).
- **Desde el track** (lo de la Fase 1): ruta, fecha y avión precargados, sin horarios.
- **Editar y borrar** desde el detalle del vuelo.
- **Lo que hay que decidir antes:** el `POST /flights` cobra el saldo. Hay que repasar en
  la bitácora qué revalida la web después de escribir (invariante 8). En la app se resuelve
  volviendo a pedir el inicio.

## Fase 4 — Preparar el vuelo (0.9 → 0.10)
- **Aeródromos:**
  - buscar y filtrar (`/api/airports/filtrar`);
  - la ficha con `ClimaAerodromo` (METAR/TAF leídos, viento por cabecera);
  - MADHEL y NOTAM desde el teléfono;
  - NOTAM en simple: se pide armado a una ruta `/api/app/…`, porque es mucha lógica para
    duplicar.
- **El plan de vuelo:** la lista y el editor (casilla por casilla), mandar a la oficina, DLA,
  CHG, CNL y "¿ya volaste?". El PDF se pide a la web y se muestra con PDFKit.
- **El briefing en PDF** de la ruta, también pedido a la web.

## Fase 5 — Lo de todos los días (0.11 →)
- **El Resumen y Tu año:** los gráficos con Swift Charts, los números de `/api/app/…`.
- **Herramientas:**
  - peso y balanceo, sobre la envolvente con Swift Charts;
  - las checklists, tildando, y también en la pantalla de vuelo;
  - la piernera con **PencilKit** en el iPad: el lápiz es justo para esto.
- **Firmas del libro y el libro en PDF:** se ven y se comparten. La captura de una firma
  con la cámara (VisionKit) limpia mejor que el navegador.
- **El Hangar:** aviones, libros, horas de antes y la cuenta.
- **La red:** feed, perfil, publicar con fotos (`PhotosPicker`), aplausos, comentarios y la
  actividad.
- **El tracker:** ver los vuelos que te comparten.

## Fase 6 — Lo que sólo una app tiene
- **Widgets:**
  - "¿Puedo volar hoy?" y las horas, en la pantalla de inicio y la bloqueada;
  - el próximo vencimiento.
- **Push nativas (APNs):** las de la red, las respuestas de la oficina ARO y los despegues
  del tracker. Hoy son push web (VAPID) y el backend tendría que mandar también por APNs.
- **Atajos de Siri / App Intents:** "¿puedo volar hoy?", "empezar a volar", "registrar el
  último vuelo".
- **CarPlay no:** no aplica en cabina.

## Lo que queda en la web
- **Pasar al CAD:** depende de la extensión o el marcador en la pestaña del CAD (ANAC
  bloquea a los servidores y la sesión es del navegador). La app puede abrir la web en la
  pantalla de Pasar al CAD.
- **El importador del libro** (PDF, fotos, planilla): se sube desde la web. Más adelante,
  quizás desde la hoja de compartir de iOS.
- **El panel de administración.**

## Distribución — lo que decide Federico
- **Hoy**, con la cuenta gratis:
  - se instala desde Xcode con el iPhone conectado y vence a los **7 días**;
  - no hay Live Activities por push, ni APNs, ni TestFlight.
- **El Apple Developer Program** (USD 99 por año) da:
  - **TestFlight**: la app se instala sin cable y dura 90 días por compilación;
  - **APNs** y **la App Store**.

  Sin él la Fase 1 anda igual (la Live Activity se actualiza desde la app), pero hay que
  reinstalar cada semana. **Conviene pagarlo antes de la 0.4**, para volar con la app sin
  depender de la Mac.
- **Para la App Store** hay que sumar la política de privacidad del GPS en segundo plano y
  la ficha de "Datos recopilados" (ubicación: sólo para la función, no vinculada a terceros).

## Cómo se verifica cada versión
- **XCTest para lo portado de la web**, con los mismos casos.
- **El simulador** de iPhone y de iPad contra el backend falso (`backend-falso` y
  `vector-falso` de `.claude/launch.json`), con capturas.
- **Un GPX de un vuelo real** como ubicación simulada para la Fase 1.
- **El iPhone de Federico** para lo que el simulador no prueba: el segundo plano, la
  batería, la Live Activity y un vuelo de verdad.
- Cada versión deja su entrada en la bitácora y sube `MARKETING_VERSION` en `project.yml`.
