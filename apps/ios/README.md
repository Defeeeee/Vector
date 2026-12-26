# Vector para iOS

App nativa en SwiftUI para iPhone y iPad (iOS 18 o más), **en desarrollo**: se instala desde Xcode,
no está en el App Store.

## Qué hace hoy (0.16.0)

- **Ingreso** con email y contraseña (`auth.vectoraero.ar/login`). Los tokens van al llavero y el
  access token se renueva solo con un 401 (`/refresh`; los refresh token son de un solo uso).
  Google todavía no.
- **Inicio**: ¿puedo volar hoy?, horas totales, camino a la PPA o PCA, pack o saldo, lista de
  chequeo y últimos vuelos. **Lo calcula la web** (`/api/app/inicio`, `apps/web/src/lib/inicio.ts`):
  la app no repite en Swift las reglas de la RAAC (invariante 6).
- **Bitácora**: el libro por mes, de a 50, con búsqueda y el detalle de cada vuelo
  (`api.vectoraero.ar/flights/history`). Las horas en UTC, como la web.
- **Mapa** (0.16): una sola pantalla para preparar y volar, a pantalla completa y sin pestañas (se sale por Menú).
  Arriba, Menú · Capas · Ruta · Buscar. La ruta va en burbujas (se tocan o se arrastran) con su NavLog y su Perfil;
  también se arrastra la línea en el mapa, y en vuelo se cambia igual ("Directo", con "Deshacer"). Capas
  combinables (cartas del AIP, nubes y terreno, METAR y viento, tráfico, espacios, puntos) y 8 casilleros de
  instrumentos que se eligen tocándolos. Dos dedos quietos miden. En pantalla ancha, todo va al costado.
  Tres vistas de un toque: Planificar, Volar y Carta. En vuelo: una banda fina que se abre, el panel al costado con el
  teléfono acostado, «Cercano» (aeródromos con pista, viento, frecuencia y directo), a quién llamás después, avisos por
  voz y el modo cabina (Más → Modo cabina), con letra grande y fondo claro.
  En la ruta, **Plan**: hora de salida, altitud según el viento, alternativa, combustible, peso, clima y NOTAM a la hora
  de pasar, «¿Salgo?», tus mínimos, qué falta guardar para volar sin señal y armar el plan de EANA. Todo calculado por
  la web (`/api/app/preparar`); lo último queda en el teléfono.
  **Circuito de tránsito** de cada cabecera (de qué lado, rumbos, altitud y dibujado), **cuándo empezar a bajar**, **hasta
  dónde llegás planeando** (con los números de tu avión, que cargás vos) y el **repaso** de cada vuelo grabado contra lo
  planificado. Los ajustes, en Menú → Planeo, bajada y circuito.
  **Para la escuela:** la **navegación de examen** (la calculás a mano, con tu ruta o una al azar, y te dice qué está mal
  y de dónde puede venir) y **que la revise tu instructor**: un link sin cuenta (`/revisar/<token>`) donde comenta sobre
  el mapa; lo que dijo aparece numerado en el tuyo, lo corregís y va otra versión al mismo link. Se entera al abrir la
  app: sin push. En «Plan», abajo de todo, y en el Menú.
  Fuentes de afuera: aviationweather.gov, Open-Meteo (por la web), NASA GIBS y Terrain Tiles (AWS).
- **Cuenta**: el perfil, links a lo que sigue en la web y cerrar sesión.

## Armar el proyecto

`Vector.xcodeproj` no va al repo: sale de `project.yml`.

```bash
brew install xcodegen
```

```bash
cd apps/ios && xcodegen generate && open Vector.xcodeproj
```

Volvé a correr `xcodegen generate` cuando agregues o muevas un archivo.

## Instalarla en tu iPhone o iPad

1. En Xcode, **Ajustes → Cuentas**: agregá tu Apple ID (equipo `73D7XMRQAB`, el del certificado
   "Apple Development" de esta Mac).
2. Conectá el iPhone o el iPad por cable (o por la misma red, una vez emparejado) y confiá en la Mac.
3. En el dispositivo: **Ajustes → Privacidad y seguridad → Modo de desarrollador** → prenderlo y
   reiniciar.
4. En Xcode elegí el dispositivo arriba y **Run** (⌘R).
5. La primera vez, en el dispositivo: **Ajustes → General → VPN y gestión de dispositivos** →
   confiar en tu perfil de desarrollador.

Con una cuenta gratuita de Apple la app deja de abrir a los **7 días** y hay que volver a darle Run;
con el programa pago (USD 99/año) dura un año y se puede pasar por TestFlight.

### A distancia, por Tailscale

Con el equipo en otra red, sin cable y sin programa pago. Una vez, con el equipo en el mismo Wi-Fi que la Mac:

```bash
apps/ios/scripts/instalar-remoto.py anotar ipad <IP de Tailscale>
```

Después, desde cualquier red (compila e instala; el equipo desbloqueado, con Tailscale y en algún Wi-Fi):

```bash
apps/ios/scripts/instalar-remoto.py instalar ipad
```

Cómo funciona y por qué, en el encabezado del script.

## Probar sin tocar producción

Con el backend falso y la web local (`backend-falso` y `vector-falso` de `.claude/launch.json`), en
el simulador:

```bash
SIMCTL_CHILD_VECTOR_AUTH_URL=http://127.0.0.1:7599/api SIMCTL_CHILD_VECTOR_API_URL=http://127.0.0.1:7599/api SIMCTL_CHILD_VECTOR_WEB_URL=http://127.0.0.1:3001 xcrun simctl launch booted ar.vectoraero.ios
```

La cuenta de prueba es la de `apps/web/marketing/recursos/backend-falso.mjs`. En compilaciones Debug,
`VECTOR_TOKEN_PRUEBA` entra con un token sin pasar por el ingreso. En Xcode, las mismas variables
van en el esquema (Run → Arguments → Environment Variables). Para el Mapa: `VECTOR_PESTANA 4`, `VECTOR_MAPA_RUTA`,
`VECTOR_MAPA_HOJA`, `VECTOR_MAPA_CAPAS` y `VECTOR_CARTAS_URL` (el backend falso no tiene cartas).

## Cómo está armada

| Dónde | Qué |
|---|---|
| `Vector/Core/Config.swift` | Las tres URLs (auth, API, web), cambiables por variable de entorno. |
| `Vector/Core/Sesion.swift` | Entrar, salir, pedir con el token y renovarlo. |
| `Vector/Core/Llavero.swift` | Los tokens en el llavero. |
| `Vector/Core/AvisosPush.swift` | Los avisos push nativos (APNs): el permiso, el token al backend (`POST /push/apns`, migración 061) y qué hacer al tocar uno (`Atajos.pedido(paraAviso:)`). |
| `Vector/Core/Cliente.swift` | Lo que se le pide a Vector. |
| `Vector/Modelos/` | Lo que vuelve, en `Decodable`. |
| `Vector/Mapa/` | `MapaVector` (MKMapView: dibujo, toques y arrastre), las capas, las cartas y el terreno. Las capas de imágenes heredan de `CapaDeTeselas`: `MKTileOverlay` las vaciaba en cada cambio de zoom. |
| `Vector/Vuelo/` | Lo que anda sin red: el catálogo de puntos, la ruta editable, el grabador y con quién hablás. |
| `Vector/Pantallas/` | Ingreso, inicio, bitácora, cuenta. |
| `Vector/Estilo/Tema.swift` | Colores, Plus Jakarta Sans e IBM Plex Mono (pasadas a TTF desde `apps/web/src/app/fonts`), rótulos y bloques sin cajas. |

## Avisos push

Los mismos avisos que el push web (te siguieron, aplaudieron, comentaron; la oficina contestó un plan; el
libro importado está listo; te compartieron un vuelo en el tracker), con el mismo texto, los manda el
backend por APNs (`apps/api/src/services/apns.py`). El permiso se pide al entrar a la Red o a la
Actividad, después de mandar un plan, o con «Prender los avisos» en Más.

- **Necesita el programa pago de Apple**: una cuenta gratuita no puede firmar `aps-environment`. Por eso
  están **apagados por defecto** (`VECTOR_PUSH_NATIVO: NO` en `project.yml`): la app se instala con una
  cuenta gratis y no pide el permiso ni muestra «Avisos» en Más. Con el programa: `YES` y `xcodegen`.
  El widget (App Groups) y el GPS en segundo plano sí andan con la cuenta gratis.
- Desde Xcode (Debug) el token es del APNs de desarrollo (`sandbox`); TestFlight y el App Store, de
  producción. El backend manda a cada uno por su host.
- En el simulador se prueba el toque sin backend:
  `xcrun simctl push booted ar.vectoraero.ios aviso.apns` con
  `{"aps":{"alert":{"title":"Ana comentó tu publicación","body":"¡Lindo!"}},"url":"/dashboard/pilotos/actividad"}`.
