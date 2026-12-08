import Foundation

/// Lo que la app le pide a Vector. Los cálculos (¿puedo volar hoy?, horas, requisitos) los hace la
/// web con su código y su RAAC citada (`/api/app/inicio`): la app no los repite.
extension Sesion {
    func inicio() async throws -> Inicio {
        let i = try Decodificar.json(Inicio.self, try await pedir(Config.web.appending(path: "api/app/inicio")))
        Instantanea.actualizar(con: i)
        return i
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

// MARK: - Compartir el vuelo (`/seguimientos` del backend)

/// Un link que el piloto ya tiene abierto (desde un plan, o "sin plan" en la web).
struct SeguimientoActivo: Decodable, Identifiable, Hashable {
    let id: String
    let token: String
    let ruta: String
    let salida_prevista: String?
    let plan_id: String?
    let avion_tipo: String?
}

struct SeguimientoCreado: Decodable {
    let id: String
    let token: String
}

struct PosicionAceptada: Decodable {
    let aceptada: Bool
    let mirando_ahora: Int?
    let vistos_total: Int?
    let ultima_vista_at: String?
    let ahora: String?
}

/// Lo que se manda al crear: la ruta escrita y el tipo de avión. La matrícula va para que el
/// backend busque al avión en ADS-B si el teléfono se queda sin señal; **no se muestra** salvo
/// que el piloto lo prenda (`mostrar_matricula`, apagado siempre desde la app por ahora).
private struct SeguimientoNuevo: Encodable {
    struct AvionCompartido: Encodable { let tipo: String; let icao: String; let matricula: String }
    let ruta: String
    let puntos: [PuntoRuta]
    let avion: AvionCompartido?
    let mostrar_matricula = false
}

extension PuntoRuta {
    /// Con los topes del backend (`PuntoRuta`: código de 20, nombre de 60, hasta 60 puntos).
    static func paraElLink(_ p: [PuntoRuta]) -> [PuntoRuta] {
        p.prefix(60).map { var q = $0; q.codigo = String(q.codigo.prefix(20)); q.nombre = String(q.nombre.prefix(60)); return q }
    }
}

/// La ruta cambiada en vuelo (`POST /seguimientos/{id}/ruta`): reemplaza la que ve la familia.
private struct RutaNueva: Encodable {
    let ruta: String
    let puntos: [PuntoRuta]
}

struct PosicionEnVivo: Encodable {
    let lat: Double
    let lon: Double
    let alt_ft: Int?
    let gs_kt: Double?
    let track: Double?
}

enum ErrorCompartir: LocalizedError {
    case servidor(String)
    var errorDescription: String? { if case .servidor(let m) = self { return m }; return nil }
}

private struct DetalleError: Decodable { let detail: String? }

extension Sesion {
    func seguimientosActivos() async throws -> [SeguimientoActivo] {
        try Decodificar.json([SeguimientoActivo].self, try await pedir(Config.api.appending(path: "seguimientos/activos")))
    }

    func crearSeguimiento(ruta: String, puntos: [PuntoRuta] = [], avion: Avion?) async throws -> SeguimientoCreado {
        let cuerpo = SeguimientoNuevo(
            ruta: ruta,
            puntos: PuntoRuta.paraElLink(puntos),
            avion: avion.map { .init(tipo: $0.type ?? "", icao: $0.icao ?? "", matricula: $0.registration) }
        )
        let (data, code) = try await enviar("POST", Config.api.appending(path: "seguimientos"), cuerpo: cuerpo)
        guard (200..<300).contains(code) else {
            let detalle = (try? JSONDecoder().decode(DetalleError.self, from: data))?.detail
            throw ErrorCompartir.servidor(detalle ?? "No se pudo crear el link (\(code)).")
        }
        return try Decodificar.json(SeguimientoCreado.self, data)
    }

    /// La ruta nueva del vuelo compartido (un "directo a"). Sin red no pasa nada: el link sigue con la anterior.
    func cambiarRutaSeguimiento(_ id: String, ruta: String, puntos: [PuntoRuta]) async {
        _ = try? await enviar("POST", Config.api.appending(path: "seguimientos/\(id)/ruta"),
                              cuerpo: RutaNueva(ruta: ruta, puntos: PuntoRuta.paraElLink(puntos)))
    }

    /// La posición del vuelo compartido. Devuelve nil si el link ya terminó (410).
    func mandarPosicion(_ id: String, _ p: PosicionEnVivo) async throws -> PosicionAceptada? {
        let (data, code) = try await enviar("POST", Config.api.appending(path: "seguimientos/\(id)/posicion"), cuerpo: p)
        if code == 410 || code == 404 { return nil }
        guard (200..<300).contains(code) else { throw ErrorVector.servidor(code) }
        return try Decodificar.json(PosicionAceptada.self, data)
    }

    func terminarSeguimiento(_ id: String) async {
        _ = try? await enviar("POST", Config.api.appending(path: "seguimientos/\(id)/terminar"))
    }
}
