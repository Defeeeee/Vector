import Foundation

/// Cargar, corregir y borrar vuelos (`/flights` del backend), como las acciones de la web
/// (`actions/flight.ts`). El cobro del pack, el CAD y el resto los resuelve el backend.
enum ErrorVuelo: LocalizedError {
    case servidor(String)
    var errorDescription: String? { if case .servidor(let m) = self { return m }; return nil }
}

private struct Detalle: Decodable { let detail: String? }
private struct AerodromoBuscado: Decodable { let icao: String? }

extension Sesion {
    func registrarVuelo(_ v: VueloParaGuardar) async throws {
        try await escribirVuelo("POST", "flights", v, "No se pudo guardar el vuelo")
    }

    func corregirVuelo(_ id: String, _ v: VueloParaGuardar) async throws {
        try await escribirVuelo("PATCH", "flights/\(id)", v, "No se pudo guardar el cambio")
    }

    func borrarVuelo(_ id: String) async throws {
        let (data, code) = try await enviar("DELETE", Config.api.appending(path: "flights/\(id)"))
        guard (200..<300).contains(code) else {
            throw ErrorVuelo.servidor((try? JSONDecoder().decode(Detalle.self, from: data))?.detail ?? "No se pudo borrar el vuelo (\(code)).")
        }
        libroCambio()
    }

    private func escribirVuelo(_ metodo: String, _ ruta: String, _ v: VueloParaGuardar, _ falla: String) async throws {
        let (data, code) = try await enviar(metodo, Config.api.appending(path: ruta), cuerpo: v)
        guard (200..<300).contains(code) else {
            throw ErrorVuelo.servidor((try? JSONDecoder().decode(Detalle.self, from: data))?.detail ?? "\(falla) (\(code)).")
        }
        libroCambio()
    }
}

/// Un código de aeródromo escrito a mano, como lo guarda la web (`canonical`): el OACI si lo tiene.
/// Primero el paquete del teléfono (anda sin red); si no está ahí, `/api/airports/search?icao=`
/// (que también conoce los LAD y los aeródromos sin ficha). `nil` = no existe o no se pudo saber.
enum CodigoAerodromo {
    @MainActor
    static func canonico(_ texto: String) async -> String? {
        let t = texto.trimmingCharacters(in: .whitespaces).uppercased()
        guard t.range(of: #"^[A-Z0-9]{2,8}$"#, options: .regularExpression) != nil else { return nil }
        if let a = DatosParaVolar.shared.datos?.aerodromos.first(where: { $0.icao == t || $0.local == t }) {
            return a.icao.isEmpty ? t : a.icao
        }
        var c = URLComponents(url: Config.web.appending(path: "api/airports/search"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "icao", value: t)]
        var pedido = URLRequest(url: c.url!)
        pedido.timeoutInterval = 8
        guard let (d, r) = try? await URLSession.shared.data(for: pedido), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let icao = (try? JSONDecoder().decode(AerodromoBuscado.self, from: d))?.icao ?? ""
        return icao.isEmpty ? t : icao
    }
}
