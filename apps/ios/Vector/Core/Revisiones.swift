import Foundation

/// «Que la revise tu instructor» (0.16; `/revisiones` del backend, migración 062). Sale el nombre de pila, la ruta con
/// sus cuentas y el **tipo** de avión: nunca la matrícula ni nada de la bitácora. El backend rechaza un campo de más.
struct NavegacionARevisar: Codable, Equatable {
    struct P: Codable, Equatable { var codigo, nombre: String; var lat, lon: Double }
    struct T: Codable, Equatable { var nm, rumbo: Double; var magnetico: Bool; var viento_de, viento_kt, gs, minutos, litros: Double? }
    var puntos: [P]
    var tramos: [T]
    var altitud_ft: Double
    var salida: String?
    var avion_tipo: String?
    var tas_kt: Double?
    var consumo_lph: Double?
    var alternativa: String?

    /// La ruta que se está armando. nil con menos de dos puntos.
    @MainActor static func deLaRuta(_ a: RutaActiva, avion: Avion?, salida: Date?) -> NavegacionARevisar? {
        let p = PuntoRuta.paraElLink(a.puntos)
        guard p.count > 1 else { return nil }
        func r(_ x: Double?, _ k: Double = 10) -> Double? { x.map { ($0 * k).rounded() / k } }
        let tramos = Planilla.tramos(p, avion: avion, vientos: a.vientos, catalogo: DatosParaVolar.shared.catalogo).map { t in
            T(nm: r(t.nm)!, rumbo: r(t.derrota)!, magnetico: t.magnetico, viento_de: t.viento.map { ($0.direccion.rounded() + 360).truncatingRemainder(dividingBy: 360) }, viento_kt: r(t.viento?.velocidad, 1),
              gs: r(t.gsKt), minutos: r(t.minutos), litros: r(t.litros))
        }
        let positivo = { (x: Double?) in x.flatMap { $0 > 0 ? $0 : nil } }
        return .init(puntos: p.map { .init(codigo: $0.codigo, nombre: $0.nombre, lat: $0.lat, lon: $0.lon) }, tramos: tramos, altitud_ft: a.altitudFt,
                     salida: salida.map { ISO8601DateFormatter().string(from: $0) }, avion_tipo: avion?.type.flatMap { $0.isEmpty ? nil : String($0.prefix(60)) },
                     tas_kt: positivo(avion?.cruise_tas_kt), consumo_lph: positivo(avion?.fuel_burn_lph), alternativa: a.alternativa)
    }

    /// Qué cambió desde la que se mandó, para decirlo. El viento no cuenta: cambia solo con cada pronóstico. Una hora
    /// de salida sin elegir tampoco: se corre sola.
    func cambios(desde o: NavegacionARevisar) -> [String] {
        func lugares(_ n: NavegacionARevisar) -> [String] { n.puntos.map { "\(Int(($0.lat * 1000).rounded())) \(Int(($0.lon * 1000).rounded()))" } }
        var out: [String] = []
        if lugares(self) != lugares(o) { out.append("Ruta: \(nombres.joined(separator: " "))") }
        if altitud_ft != o.altitud_ft { out.append("Altitud: \(Formato.entero(Int(altitud_ft))) ft, antes \(Formato.entero(Int(o.altitud_ft)))") }
        if avion_tipo != o.avion_tipo || tas_kt != o.tas_kt || consumo_lph != o.consumo_lph { out.append("Avión: \(avion_tipo ?? "sin elegir")") }
        if let s = salida.flatMap(Formato.iso), o.salida.flatMap(Formato.iso).map({ abs($0.timeIntervalSince(s)) >= 60 }) ?? true { out.append("Salida: \(Hora.argentina(s))") }
        if alternativa != o.alternativa { out.append("Alternativa: \(alternativa ?? "sin elegir")") }
        return out
    }

    var nombres: [String] { puntos.map { Planilla.nombreCorto(PuntoRuta(codigo: $0.codigo, nombre: $0.nombre, lat: $0.lat, lon: $0.lon)) } }
}

struct RevisionNav: Codable, Identifiable, Equatable {
    struct Comentario: Codable, Identifiable, Equatable {
        let id, autor, nombre, texto: String
        let ancla: String?
        let lat, lon: Double?
        let version: Int
        let resuelto_at: String?
        let created_at: String
        var delRevisor: Bool { autor == "revisor" }
        var punto: Punto? { lat.flatMap { a in lon.map { Punto(lat: a, lon: $0) } } }
    }
    let id, token, nombre, nota: String
    let datos: NavegacionARevisar
    let version: Int
    let visto_at, visto_por: String?
    let updated_at, vence_at: String
    let comentarios: [Comentario]

    var url: URL { Config.web.appending(path: "revisar/\(token)") }
    var sinCorregir: Int { comentarios.filter { $0.delRevisor && $0.resuelto_at == nil }.count }
    /// Lo que se ve de un vistazo. "Vista" es que alguien con el link la marcó: no es una aprobación.
    var estado: String {
        if sinCorregir > 0 { return sinCorregir == 1 ? "1 comentario sin corregir" : "\(sinCorregir) comentarios sin corregir" }
        if let v = visto_por { return "Vista por \(v)" }
        return comentarios.contains(where: \.delRevisor) ? "Todo corregido" : "Todavía sin comentarios"
    }
}

/// Las revisiones de la cuenta. Se leen al abrir el Mapa y al volver a la app: sin push (cuenta gratis de Apple),
/// es así como el alumno se entera de que le contestaron.
@MainActor
final class Revisiones: ObservableObject {
    static let shared = Revisiones()
    /// nil = todavía no se pudieron leer, no "no hay".
    @Published private(set) var todas: [RevisionNav]?
    @Published private(set) var error: String?

    private static let url = Config.api.appending(path: "revisiones")
    private struct Entrada: Encodable { let datos: NavegacionARevisar; let nota: String }
    private struct Texto: Encodable { let texto: String }
    private struct Resuelto: Encodable { let resuelto: Bool }
    private struct Detalle: Decodable { let detail: String? }

    func olvidar() { todas = nil; error = nil }

    func cargar(_ s: Sesion) async {
        do {
            todas = try Decodificar.json([RevisionNav].self, try await s.pedir(Self.url))
            error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    /// La que se mandó con esta misma ruta, para mostrar sus comentarios en el mapa.
    func deLaRuta(_ p: [PuntoRuta]) -> RevisionNav? {
        todas?.first { r in r.datos.puntos.count == p.count && zip(r.datos.puntos, p).allSatisfy { abs($0.lat - $1.lat) < 0.001 && abs($0.lon - $1.lon) < 0.001 } }
    }

    private func mandar(_ s: Sesion, _ metodo: String, _ url: URL, _ cuerpo: (any Encodable)? = nil) async throws -> RevisionNav {
        let (d, c) = try await s.enviar(metodo, url, cuerpo: cuerpo)
        guard (200..<300).contains(c) else {
            throw ErrorCompartir.servidor((c == 400 || c == 404 ? (try? JSONDecoder().decode(Detalle.self, from: d))?.detail : nil) ?? "No se pudo mandar (\(c)). Probá de nuevo en un rato.")
        }
        let r = try Decodificar.json(RevisionNav.self, d)
        todas = [r] + (todas ?? []).filter { $0.id != r.id }
        return r
    }

    func crear(_ s: Sesion, _ d: NavegacionARevisar, nota: String) async throws -> RevisionNav { try await mandar(s, "POST", Self.url, Entrada(datos: d, nota: nota)) }
    func otraVersion(_ s: Sesion, _ id: String, _ d: NavegacionARevisar, nota: String) async throws { _ = try await mandar(s, "PUT", Self.url.appending(path: id), Entrada(datos: d, nota: nota)) }
    func contestar(_ s: Sesion, _ id: String, _ t: String) async throws { _ = try await mandar(s, "POST", Self.url.appending(path: "\(id)/comentarios"), Texto(texto: t)) }
    func resolver(_ s: Sesion, _ id: String, _ comentario: String, _ si: Bool) async throws { _ = try await mandar(s, "POST", Self.url.appending(path: "\(id)/comentarios/\(comentario)/resuelto"), Resuelto(resuelto: si)) }

    func borrar(_ s: Sesion, _ id: String) async throws {
        let (_, c) = try await s.enviar("DELETE", Self.url.appending(path: id))
        guard (200..<300).contains(c) || c == 404 else { throw ErrorCompartir.servidor("No se pudo borrar (\(c)). El link sigue andando.") }
        todas?.removeAll { $0.id == id }
    }
}
