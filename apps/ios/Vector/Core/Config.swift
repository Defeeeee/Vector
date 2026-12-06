import Foundation

/// Adónde habla la app. En el simulador se puede apuntar al backend falso con variables del
/// esquema (`VECTOR_AUTH_URL`, `VECTOR_API_URL`, `VECTOR_WEB_URL`), como `npm run dev` en la web.
enum Config {
    /// Un valor de desarrollo: del entorno (`SIMCTL_CHILD_…`) o de los argumentos de lanzamiento
    /// (`simctl launch … -VECTOR_API_URL http://…`), que llegan aunque el entorno no.
    static func desarrollo(_ clave: String) -> String? {
        ProcessInfo.processInfo.environment[clave]
            ?? UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[clave] as? String
    }

    private static func url(_ clave: String, _ porDefecto: String) -> URL {
        URL(string: desarrollo(clave) ?? porDefecto)!
    }
    /// `auth.vectoraero.ar` → `/api/auth` del backend (Traefik le agrega el prefijo).
    static let auth = url("VECTOR_AUTH_URL", "https://auth.vectoraero.ar")
    /// `api.vectoraero.ar` → `/api` del backend, **sin** `/api` (invariante 9).
    static let api = url("VECTOR_API_URL", "https://api.vectoraero.ar")
    /// La web: lo que ya calcula ella (el inicio) y los links para abrir allá.
    static let web = url("VECTOR_WEB_URL", "https://vectoraero.ar")
    /// Los links públicos de un vuelo compartido: `tracker.vectoraero.ar/seguir/<token>`.
    static let tracker = url("VECTOR_TRACKER_URL", "https://tracker.vectoraero.ar")
}
