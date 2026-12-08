import Foundation

// Herramientas (0.11): checklists y peso y balanceo. `Sesion.pedir`, `enviar` y `enviarCrudo`
// (Sesion.swift) ya ponen el token y renuevan; acá están los modelos y los pedidos de cada pantalla.
// El formato de la checklist y la cuenta de peso y balanceo **no se repiten**: los hace la web
// (`/api/app/checklists`, `/api/app/checklists/parsear`, `/api/app/peso-balanceo`).

// MARK: - Checklists

struct ElementoChecklist: Codable, Hashable {
    let tipo: String
    let texto: String
    let sub: [String]
    var esPaso: Bool { tipo == "paso" }
}

struct SeccionChecklist: Codable, Hashable {
    let titulo: String?
    let elementos: [ElementoChecklist]
}

struct EstructuraChecklist: Codable, Hashable {
    let secciones: [SeccionChecklist]
}

/// Una checklist del piloto ya parseada por la web. `texto` es lo que escribió (para editarla).
struct ChecklistApp: Codable, Identifiable, Hashable {
    let id: String
    let nombre: String
    let texto: String
    let actualizada: String?
    let estructura: EstructuraChecklist
    let avionIds: [String]
}

struct PaqueteChecklists: Codable {
    let checklists: [ChecklistApp]
    let servidoEn: String
}

/// La última copia de las checklists, en el teléfono, para usarlas sin señal (es para cabina).
enum ChecklistsGuardadas {
    private static var archivo: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appending(path: "checklists.json")
    }

    static func guardar(_ p: PaqueteChecklists) {
        guard let d = try? JSONEncoder().encode(p) else { return }
        try? d.write(to: archivo, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func leer() -> PaqueteChecklists? {
        guard let d = try? Data(contentsOf: archivo) else { return nil }
        return try? JSONDecoder().decode(PaqueteChecklists.self, from: d)
    }

    static func borrar() { try? FileManager.default.removeItem(at: archivo) }

    /// La checklist asignada a un avión, de la última copia: para la pantalla de vuelo, sin red.
    static func de(avionId: String) -> ChecklistApp? {
        leer()?.checklists.first { $0.avionIds.contains(avionId) }
    }
}

struct VistaPreviaChecklist: Decodable {
    let estructura: EstructuraChecklist
    let motivo: String?
}

private struct CuerpoParsear: Encodable { let nombre: String; let texto: String }
private struct CuerpoChecklist: Encodable { let nombre: String; let texto: String }
private struct CuerpoAviones: Encodable { let aircraft_ids: [String] }
private struct IdCreado: Decodable { let id: String? }
private struct DetalleBackend: Decodable {
    struct Extra: Decodable { let message: String? }
    let detail: String?
    let extra: [Extra]?
    let error: String?
    /// Lo que el backend o la web dicen que falló, sin el "Value error, " de pydantic.
    var motivo: String? {
        if let d = detail, !d.hasPrefix("Validation failed") { return d }
        if let m = extra?.compactMap(\.message).first { return m.replacingOccurrences(of: "Value error, ", with: "") }
        return error
    }
}

private func motivo(_ data: Data, _ porDefecto: String) -> ErrorVuelo {
    .servidor((try? JSONDecoder().decode(DetalleBackend.self, from: data))?.motivo ?? porDefecto)
}

extension Sesion {
    /// Las checklists, de la web. Sin red (o con la web caída) vuelve la última copia guardada y lo dice.
    func checklists() async throws -> (paquete: PaqueteChecklists, copia: Bool) {
        do {
            let p = try Decodificar.json(PaqueteChecklists.self, try await pedir(Config.web.appending(path: "api/app/checklists")))
            ChecklistsGuardadas.guardar(p)
            return (p, false)
        } catch ErrorVector.sesionVencida {
            throw ErrorVector.sesionVencida
        } catch {
            if let copia = ChecklistsGuardadas.leer() { return (copia, true) }
            throw error
        }
    }

    /// La vista previa del editor: la web parsea y valida con los mismos topes que el backend.
    func parsearChecklist(nombre: String, texto: String) async throws -> VistaPreviaChecklist {
        let (data, code) = try await enviar("POST", Config.web.appending(path: "api/app/checklists/parsear"), cuerpo: CuerpoParsear(nombre: nombre, texto: texto))
        guard (200..<300).contains(code) else { throw motivo(data, "No se pudo armar la vista previa (\(code)).") }
        return try Decodificar.json(VistaPreviaChecklist.self, data)
    }

    func crearChecklist(nombre: String, texto: String) async throws -> String {
        let (data, code) = try await enviar("POST", Config.api.appending(path: "checklists"), cuerpo: CuerpoChecklist(nombre: nombre, texto: texto))
        guard (200..<300).contains(code) else { throw motivo(data, "No se pudo crear la checklist (\(code)).") }
        guard let id = (try? JSONDecoder().decode(IdCreado.self, from: data))?.id else { throw ErrorVuelo.servidor("No se pudo crear la checklist.") }
        return id
    }

    func guardarChecklist(id: String, nombre: String, texto: String) async throws {
        let (data, code) = try await enviar("PUT", Config.api.appending(path: "checklists/\(id)"), cuerpo: CuerpoChecklist(nombre: nombre, texto: texto))
        guard (200..<300).contains(code) else { throw motivo(data, "No se pudo guardar la checklist (\(code)).") }
    }

    func borrarChecklist(id: String) async throws {
        let (data, code) = try await enviar("DELETE", Config.api.appending(path: "checklists/\(id)"))
        guard (200..<300).contains(code) else { throw motivo(data, "No se pudo borrar la checklist (\(code)).") }
    }

    /// Deja la checklist asignada exactamente a esos aviones; los demás quedan sin ella.
    func asignarChecklist(id: String, avionIds: [String]) async throws {
        let (data, code) = try await enviar("PUT", Config.api.appending(path: "checklists/\(id)/aviones"), cuerpo: CuerpoAviones(aircraft_ids: avionIds))
        guard (200..<300).contains(code) else { throw motivo(data, "No se pudieron asignar los aviones (\(code)).") }
    }
}

// MARK: - Peso y balanceo

/// Para que un perfil guardado con otra forma no rompa la lectura de toda la lista de aviones.
struct Tolerante<T: Decodable>: Decodable {
    let valor: T?
    init(from decoder: Decoder) throws { valor = try? T(from: decoder) }
}

struct EstacionPB: Codable, Identifiable, Hashable {
    var id: String
    var nombre: String
    var brazo: Double
    /// Peso máximo, o litros si es combustible.
    var max: Double?
    var combustible: Bool?
    var esCombustible: Bool { combustible == true }
}

/// Lo que el piloto copia del manual del avión (`PerfilPesoBalanceo` de la web). Vector no trae
/// datos de ningún avión.
struct PerfilPB: Codable, Hashable {
    struct Vacio: Codable, Hashable { var peso: Double; var brazo: Double }
    var unidadPeso: String
    var unidadBrazo: String
    var vacio: Vacio
    var estaciones: [EstacionPB]
    var maxDespegue: Double
    var maxAterrizaje: Double?
    /// Los vértices en orden, cada uno [brazo, peso].
    var envolvente: [[Double]]
}

struct EstadoPB: Decodable, Hashable {
    let peso: Double
    let momento: Double
    let cg: Double
    let dentro: Bool
    let excedeMaximo: Bool
    var bien: Bool { dentro && !excedeMaximo }
}

struct ResultadoPB: Decodable, Hashable {
    let despegue: EstadoPB
    let aterrizaje: EstadoPB
    let avisos: [String]
}

struct RespuestaPB: Decodable {
    let falta: [String]
    let resultado: ResultadoPB?
}

private struct CuerpoPB: Encodable {
    let perfil: PerfilPB
    let cargas: [String: Double]
    let quemadoL: Double
}
private struct PerfilNuevo: Decodable { let perfil: PerfilPB }
private struct CuerpoPatchPB: Encodable { let peso_balanceo: PerfilPB }

extension Sesion {
    /// La cuenta de la web (`lib/peso-balanceo.ts`): lo que falta del perfil o el resultado.
    func calcularPesoBalanceo(perfil: PerfilPB, cargas: [String: Double], quemadoL: Double) async throws -> RespuestaPB {
        let (data, code) = try await enviar("POST", Config.web.appending(path: "api/app/peso-balanceo"), cuerpo: CuerpoPB(perfil: perfil, cargas: cargas, quemadoL: quemadoL))
        guard (200..<300).contains(code) else { throw motivo(data, "No se pudo hacer la cuenta (\(code)).") }
        return try Decodificar.json(RespuestaPB.self, data)
    }

    /// Con qué arranca quien todavía no cargó los datos de su avión.
    func perfilPBParaEmpezar() async throws -> PerfilPB {
        try Decodificar.json(PerfilNuevo.self, try await pedir(Config.web.appending(path: "api/app/peso-balanceo"))).perfil
    }

    /// Guarda los datos del manual en el avión (`aircraft.peso_balanceo`), como la web.
    func guardarPesoBalanceo(avionId: String, perfil: PerfilPB) async throws {
        let (data, code) = try await enviar("PATCH", Config.api.appending(path: "aircraft/\(avionId)"), cuerpo: CuerpoPatchPB(peso_balanceo: perfil))
        guard (200..<300).contains(code) else { throw motivo(data, "No se pudo guardar el peso y balanceo del avión (\(code)).") }
    }
}
