# Vector para iOS

App nativa en SwiftUI para iPhone y iPad (iOS 18 o más), **en desarrollo**: se instala desde Xcode,
no está en el App Store.

## Qué hace hoy (0.1.0)

- **Ingreso** con email y contraseña (`auth.vectoraero.ar/login`). Los tokens van al llavero y el
  access token se renueva solo con un 401 (`/refresh`; los refresh token son de un solo uso).
  Google todavía no.
- **Inicio**: ¿puedo volar hoy?, horas totales, camino a la PPA o PCA, pack o saldo, lista de
  chequeo y últimos vuelos. **Lo calcula la web** (`/api/app/inicio`, `apps/web/src/lib/inicio.ts`):
  la app no repite en Swift las reglas de la RAAC (invariante 6).
- **Bitácora**: el libro por mes, de a 50, con búsqueda y el detalle de cada vuelo
  (`api.vectoraero.ar/flights/history`). Las horas en UTC, como la web.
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

## Probar sin tocar producción

Con el backend falso y la web local (`backend-falso` y `vector-falso` de `.claude/launch.json`), en
el simulador:

```bash
SIMCTL_CHILD_VECTOR_AUTH_URL=http://127.0.0.1:7599/api SIMCTL_CHILD_VECTOR_API_URL=http://127.0.0.1:7599/api SIMCTL_CHILD_VECTOR_WEB_URL=http://127.0.0.1:3001 xcrun simctl launch booted ar.vectoraero.ios
```

La cuenta de prueba es la de `apps/web/marketing/recursos/backend-falso.mjs`. En compilaciones Debug,
`VECTOR_TOKEN_PRUEBA` entra con un token sin pasar por el ingreso. En Xcode, las mismas variables
van en el esquema (Run → Arguments → Environment Variables).

## Cómo está armada

| Dónde | Qué |
|---|---|
| `Vector/Core/Config.swift` | Las tres URLs (auth, API, web), cambiables por variable de entorno. |
| `Vector/Core/Sesion.swift` | Entrar, salir, pedir con el token y renovarlo. |
| `Vector/Core/Llavero.swift` | Los tokens en el llavero. |
| `Vector/Core/Cliente.swift` | Lo que se le pide a Vector. |
| `Vector/Modelos/` | Lo que vuelve, en `Decodable`. |
| `Vector/Pantallas/` | Ingreso, inicio, bitácora, cuenta. |
| `Vector/Estilo/Tema.swift` | Colores, Plus Jakarta Sans e IBM Plex Mono (pasadas a TTF desde `apps/web/src/app/fonts`), rótulos y bloques sin cajas. |
