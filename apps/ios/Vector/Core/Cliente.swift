import Foundation

/// Lo que la app le pide a Vector. Los cálculos (¿puedo volar hoy?, horas, requisitos) los hace la
/// web con su código y su RAAC citada (`/api/app/inicio`): la app no los repite.
extension Sesion {
    func inicio() async throws -> Inicio {
        try Decodificar.json(Inicio.self, try await pedir(Config.web.appending(path: "api/app/inicio")))
    }

    func vuelos(offset: Int, buscar: String?) async throws -> PaginaVuelos {
        var c = URLComponents(url: Config.api.appending(path: "flights/history"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "offset", value: String(offset))]
        if let b = buscar?.trimmingCharacters(in: .whitespaces), !b.isEmpty { c.queryItems?.append(URLQueryItem(name: "q", value: b)) }
        return try Decodificar.json(PaginaVuelos.self, try await pedir(c.url!))
    }

    func aviones() async throws -> [Avion] {
        try Decodificar.json([Avion].self, try await pedir(Config.api.appending(path: "aircraft")))
    }

    /// `/profiles` devuelve una lista con el perfil propio.
    func perfil() async throws -> Perfil? {
        try Decodificar.json([Perfil].self, try await pedir(Config.api.appending(path: "profiles"))).first
    }
}

enum Decodificar {
    static func json<T: Decodable>(_ t: T.Type, _ d: Data) throws -> T {
        do { return try JSONDecoder().decode(t, from: d) } catch {
            #if DEBUG
            print("No se pudo leer \(T.self): \(error)")
            #endif
            throw error
        }
    }
}
