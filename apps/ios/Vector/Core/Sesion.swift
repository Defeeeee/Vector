import Foundation
import WidgetKit

enum ErrorVector: LocalizedError {
    case credenciales
    case sesionVencida
    case servidor(Int)
    case red

    var errorDescription: String? {
        switch self {
        case .credenciales: return "El email o la contraseña no coinciden."
        case .sesionVencida: return "Tu sesión venció. Volvé a entrar."
        case .servidor(let c): return "El servidor contestó con un error (\(c)). Probá de nuevo en un rato."
        case .red: return "No hay conexión con Vector. Revisá la señal."
        }
    }
}

/**
 La sesión: entrar, salir y pedir con el token. El access token de Supabase dura una hora; con un
 401 se canjea el refresh token **una sola vez** (son de un solo uso: cada canje devuelve un par nuevo
 y hay que guardar los dos, ver `/auth/refresh` del backend) y se reintenta. Si el canje falla, se sale.
 */
@MainActor
final class Sesion: ObservableObject {
    enum Estado { case cargando, afuera, adentro }

    @Published private(set) var estado: Estado = .cargando
    /// Sube cada vez que la app escribe en el libro: el inicio y la bitácora se vuelven a pedir.
    @Published private(set) var cambiosEnLibro = 0
    func libroCambio() { cambiosEnLibro += 1 }
    private var tokens: Tokens?
    private var renovando: Task<Tokens, Error>?

    /// El backend real manda los tres; el falso de pruebas, sólo el access token.
    private struct RespuestaAuth: Decodable {
        let access_token: String
        let refresh_token: String?
        let user_id: String?
    }

    func arrancar() async {
        guard estado == .cargando else { return }
        tokens = Llavero.leer()
        #if DEBUG
        // Sólo en desarrollo: un token del backend falso para probar sin tipear (`simctl launch`).
        if let t = Config.desarrollo("VECTOR_TOKEN_PRUEBA") { tokens = Tokens(access: t, refresh: "", userId: "prueba") }
        #endif
        estado = tokens == nil ? .afuera : .adentro
    }

    func ingresar(email: String, contrasena: String) async throws {
        var req = URLRequest(url: Config.auth.appending(path: "login"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["email": email.trimmingCharacters(in: .whitespaces), "password": contrasena])
        let (data, resp) = try await enviar(req)
        guard let http = resp as? HTTPURLResponse else { throw ErrorVector.red }
        if http.statusCode == 401 || http.statusCode == 400 { throw ErrorVector.credenciales }
        guard (200..<300).contains(http.statusCode) else { throw ErrorVector.servidor(http.statusCode) }
        let r = try JSONDecoder().decode(RespuestaAuth.self, from: data)
        let t = Tokens(access: r.access_token, refresh: r.refresh_token ?? "", userId: r.user_id ?? "")
        Llavero.guardar(t)
        tokens = t
        estado = .adentro
    }

    func salir() {
        renovando?.cancel()
        renovando = nil
        tokens = nil
        Llavero.borrar()
        Sesion.borrarJeppesen()
        // Los widgets no muestran nada de una cuenta que ya no está.
        Instantanea.borrar()
        WidgetCenter.shared.reloadAllTimelines()
        // El token de avisos lo da de baja `cerrarSesion` antes de llegar acá (`Core/AvisosPush.swift`).
        AvisosPush.olvidarToken()
        estado = .afuera
    }

    /// Un GET con el token, contra el backend (`Config.api`) o la web (`Config.web`).
    func pedir(_ url: URL) async throws -> Data {
        let (data, code) = try await enviar("GET", url)
        guard (200..<300).contains(code) else { throw ErrorVector.servidor(code) }
        return data
    }

    /// Un pedido con el token y, si hace falta, un cuerpo JSON. Un 401 renueva una vez y
    /// reintenta; si no se puede, cierra la sesión. Los demás códigos los mira quien llama
    /// (el 410 de un seguimiento que terminó no es un error de la sesión).
    func enviar(_ metodo: String, _ url: URL, cuerpo: (any Encodable)? = nil) async throws -> (Data, Int) {
        try await enviarCrudo(metodo, url, try cuerpo.map { try JSONEncoder().encode($0) })
    }

    /// Lo mismo con el cuerpo JSON ya armado (el formulario del plan va como diccionario).
    func enviarCrudo(_ metodo: String, _ url: URL, _ json: Data?) async throws -> (Data, Int) {
        try await enviarConTipo(metodo, url, json, tipo: "application/json", espera: 20)
    }

    /// Un multipart (las fotos de una publicación), con más espera: subir cuatro fotos tarda más que un GET.
    func enviarMultipart(_ url: URL, _ cuerpo: Data, limite: String) async throws -> (Data, Int) {
        try await enviarConTipo("POST", url, cuerpo, tipo: "multipart/form-data; boundary=\(limite)", espera: 90)
    }

    private func enviarConTipo(_ metodo: String, _ url: URL, _ cuerpo: Data?, tipo: String, espera: TimeInterval) async throws -> (Data, Int) {
        guard let t = tokens else { throw ErrorVector.sesionVencida }
        let (data, code) = try await conToken(url, t.access, metodo, cuerpo, tipo, espera)
        guard code == 401 else { return (data, code) }
        let nuevos: Tokens
        do { nuevos = try await renovar(t) } catch ErrorVector.red { throw ErrorVector.red } catch { salir(); throw ErrorVector.sesionVencida }
        let (d2, c2) = try await conToken(url, nuevos.access, metodo, cuerpo, tipo, espera)
        if c2 == 401 { salir(); throw ErrorVector.sesionVencida }
        return (d2, c2)
    }

    private func conToken(_ url: URL, _ access: String, _ metodo: String = "GET", _ cuerpo: Data? = nil,
                          _ tipo: String = "application/json", _ espera: TimeInterval = 20) async throws -> (Data, Int) {
        var req = URLRequest(url: url)
        req.httpMethod = metodo
        req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        if let cuerpo {
            req.httpBody = cuerpo
            req.setValue(tipo, forHTTPHeaderField: "Content-Type")
        }
        req.timeoutInterval = espera
        let (data, resp) = try await enviar(req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Un solo canje a la vez: dos pedidos que vencen juntos esperan el mismo.
    private func renovar(_ viejos: Tokens) async throws -> Tokens {
        if let t = tokens, t.access != viejos.access { return t }
        if viejos.refresh.isEmpty { throw ErrorVector.sesionVencida }
        if let r = renovando { return try await r.value }
        let tarea = Task<Tokens, Error> {
            var req = URLRequest(url: Config.auth.appending(path: "refresh"))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(["refresh_token": viejos.refresh])
            let (data, resp) = try await self.enviar(req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw ErrorVector.sesionVencida }
            let r = try JSONDecoder().decode(RespuestaAuth.self, from: data)
            return Tokens(access: r.access_token, refresh: r.refresh_token ?? viejos.refresh, userId: r.user_id ?? viejos.userId)
        }
        renovando = tarea
        defer { renovando = nil }
        let nuevos = try await tarea.value
        Llavero.guardar(nuevos)
        tokens = nuevos
        return nuevos
    }

    private func enviar(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do { return try await URLSession.shared.data(for: req) } catch { throw ErrorVector.red }
    }
}
