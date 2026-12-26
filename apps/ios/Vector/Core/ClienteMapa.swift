import Foundation

/// Las rutas guardadas del Mapa (`/rutas` del backend, migración 039).
struct RutaGuardada: Decodable, Identifiable, Hashable {
    let id: String
    let nombre: String
    let ruta: String
    let aircraft_id: String?
}

private struct RutaGuardadaNueva: Encodable {
    let nombre: String
    let ruta: String
    let aircraft_id: String?
}

/// El tráfico cercano (`/api/trafico` de la web, la foto del grabador ADS-B).
struct Trafico: Decodable {
    struct Avion: Decodable, Identifiable, Hashable {
        let hex: String
        let r: String?
        let vuelo: String?
        let tipo: String?
        let lat: Double
        let lon: Double
        let altFt: Double?
        let gsKt: Double?
        let track: Double?
        let distanciaNm: Double
        var id: String { hex }
    }
    let estado: String
    let edadS: Double?
    let aviones: [Avion]
}

extension Sesion {
    func rutasGuardadas() async throws -> [RutaGuardada] {
        try Decodificar.json([RutaGuardada].self, try await pedir(Config.api.appending(path: "rutas")))
    }

    func guardarRuta(nombre: String, ruta: String, avionId: String?) async throws {
        let (_, code) = try await enviar("POST", Config.api.appending(path: "rutas"),
                                         cuerpo: RutaGuardadaNueva(nombre: nombre, ruta: ruta, aircraft_id: avionId))
        guard (200..<300).contains(code) else { throw ErrorCompartir.servidor("No se pudo guardar la ruta (\(code)).") }
    }

    func borrarRuta(_ id: String) async {
        _ = try? await enviar("DELETE", Config.api.appending(path: "rutas/\(id)"))
    }

    /// Los aviones a menos de 20 NM, sin el propio. Sin red o sin datos, nil.
    func trafico(lat: Double, lon: Double, excluir: String?) async -> Trafico? {
        var c = URLComponents(url: Config.web.appending(path: "api/trafico"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "lat", value: String(lat)), .init(name: "lon", value: String(lon))]
        if let excluir { c.queryItems?.append(.init(name: "excluir", value: excluir)) }
        guard let d = try? await pedir(c.url!) else { return nil }
        return try? JSONDecoder().decode(Trafico.self, from: d)
    }

    /// El viento pronosticado a mitad de cada tramo, a la hora en que se pasa saliendo ahora (`/api/viento`).
    func vientos(_ tramos: [TramoRuta], altitudFt: Double) async throws -> [Viento?] {
        struct Pedido: Encodable { struct P: Encodable { let lat: Double; let lon: Double; let hora: String }; let puntos: [P]; let altitudFt: Double }
        struct Respuesta: Decodable { let puntos: [Viento?] }
        var minutos = 0.0
        let f = ISO8601DateFormatter()
        let puntos = tramos.map { t -> Pedido.P in
            let m = Nav.puntoDesde(t.desde.punto, Nav.rumboVerdadero(t.desde.punto, t.hasta.punto), t.nm / 2)
            let hora = Date.now.addingTimeInterval((minutos + (t.minutos ?? 0) / 2) * 60)
            minutos += t.minutos ?? 0
            return .init(lat: m.lat, lon: m.lon, hora: f.string(from: hora))
        }
        let (d, code) = try await enviar("POST", Config.web.appending(path: "api/viento"), cuerpo: Pedido(puntos: puntos, altitudFt: altitudFt))
        guard code == 200 else { throw ErrorVector.servidor(code) }
        return try Decodificar.json(Respuesta.self, d).puntos
    }
}
