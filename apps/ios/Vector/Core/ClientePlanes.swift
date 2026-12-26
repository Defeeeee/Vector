import Foundation

/// Los planes de vuelo **ya revisados** por la web (`/api/app/planes`, `lib/plan-app.ts`): la app no
/// repite la revisión casilla por casilla de la ENR 1.10 ni arma el FPL; los dibuja y manda las
/// acciones (presentar, demora, cancelación), que son las mismas server actions de la web.
struct PlanResumen: Decodable, Identifiable, Hashable {
    let id: String
    let salida: String?
    let destino: String?
    let matricula: String?
    let estado: String
    let salidaArgentina: String?
    let salidaUtc: String?
    let respuesta: String?
    let actualizado: String

    var tramo: String { "\(salida ?? "····") → \(destino ?? "····")" }
}

struct PlanDetalle: Decodable {
    struct Problema: Decodable, Hashable { let campo: String; let mensaje: String }
    struct Mapa: Decodable { let ruta: String; let salteados: [String]; let aircraftId: String? }
    struct Registrar: Decodable { let aircraftId: String?; let ruta: String?; let fecha: String? }
    struct Envio: Decodable, Hashable { let tipo: String; let a: String; let hora: String }
    struct Respuesta: Decodable, Hashable { let de: String; let asunto: String; let texto: String; let clasificacion: String; let hora: String }

    let id: String
    let salida: String?
    let destino: String?
    let matricula: String?
    let estado: String
    let salidaArgentina: String?
    let salidaUtc: String?
    let respuesta: String?
    let completo: Bool
    let porcentaje: Int
    let errores: [Problema]
    let avisos: [Problema]
    let fpl: String?
    let ruta: String
    let nivel: String
    let velocidad: String
    let eet: String
    let autonomia: String
    let personas: String
    let demoras: Int
    let puedeDemorar: Bool
    let puedeCancelar: Bool
    let puedeMandar: Bool
    let preguntarSiVolo: Bool
    let mapa: Mapa
    let registrar: Registrar?
    let envios: [Envio]
    let respuestas: [Respuesta]

    /// "Registrar el vuelo": avión, ruta y fecha, **nunca horarios** (Federico: no coinciden con lo real).
    var prellenado: PrellenadoVuelo {
        let partes = (registrar?.ruta ?? "").split(separator: " ").map(String.init)
        return PrellenadoVuelo(fecha: registrar?.fecha, origen: partes.first ?? salida, destino: partes.count > 1 ? partes.last : destino,
                               avionId: registrar?.aircraftId, aterrizajes: nil, planVueloId: id)
    }
}

enum AccionPlan: String {
    case mandar, demora, cancelar
    case noLoVole = "no-lo-vole"
}

private struct ErrorDeLaWeb: Decodable { let error: String? }
private struct PedidoAccion: Encodable { let accion: String; let hora: String? }

extension Sesion {
    private var planesURL: URL { Config.web.appending(path: "api/app/planes") }

    func planes() async throws -> [PlanResumen] {
        try Decodificar.json([PlanResumen].self, try await pedir(planesURL))
    }

    func plan(_ id: String) async throws -> PlanDetalle {
        try Decodificar.json(PlanDetalle.self, try await pedir(planesURL.appending(path: id)))
    }

    /// El formulario de EANA en PDF, armado por la web con la firma guardada. Va a un temporal: es
    /// del piloto y se puede compartir.
    func pdfPlan(_ p: PlanDetalle) async throws -> URL {
        let (data, code) = try await enviar("GET", planesURL.appending(path: p.id).appending(path: "pdf"))
        guard code == 200 else {
            throw ErrorVuelo.servidor((try? JSONDecoder().decode(ErrorDeLaWeb.self, from: data))?.error ?? "No se pudo armar el PDF (\(code)).")
        }
        let nombre = "Plan \(p.salida ?? "")-\(p.destino ?? "").pdf"
        let url = FileManager.default.temporaryDirectory.appending(path: nombre)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Presentar, demorar (con la hora nueva en UTC, "1830") o cancelar ante la oficina, o "No lo volé".
    func accionPlan(_ id: String, _ accion: AccionPlan, hora: String? = nil) async throws {
        let (data, code) = try await enviar("POST", planesURL.appending(path: id).appending(path: "accion"),
                                            cuerpo: PedidoAccion(accion: accion.rawValue, hora: hora))
        guard (200..<300).contains(code) else {
            throw ErrorVuelo.servidor((try? JSONDecoder().decode(ErrorDeLaWeb.self, from: data))?.error ?? "No se pudo (\(code)).")
        }
    }
}

/// Una oficina ARO para el selector del editor: las cercanas a la salida primero.
struct OficinaParaElegir: Decodable, Hashable { let oaci: String; let nombre: String; let cerca: Bool }

/// El formulario del plan tal cual lo guarda la web (`FormularioPlan`), como diccionario: la app edita
/// las casillas que muestra y devuelve el resto intacto (supervivencia, botes, el origen de cada dato…).
struct FormularioCrudo: @unchecked Sendable {
    var valores: [String: Any]
}

private struct ConOficinas: Decodable { let oficinas: [OficinaParaElegir]? }

extension Sesion {
    /// El plan revisado, su formulario y las oficinas (`GET /api/app/planes/{id}`).
    func planParaEditar(_ id: String) async throws -> (PlanDetalle, FormularioCrudo, [OficinaParaElegir]) {
        try Self.leerEditor(try await pedir(Config.web.appending(path: "api/app/planes").appending(path: id)))
    }

    /// Guarda el formulario entero (`PUT`), por las acciones de la web; contesta con la revisión nueva.
    func guardarPlan(_ id: String, _ f: FormularioCrudo, nuevo: Bool) async throws -> (PlanDetalle, FormularioCrudo, [OficinaParaElegir]) {
        let cuerpo = try JSONSerialization.data(withJSONObject: ["formulario": f.valores, "nuevo": nuevo])
        let (data, code) = try await enviarCrudo("PUT", Config.web.appending(path: "api/app/planes").appending(path: id), cuerpo)
        guard (200..<300).contains(code) else {
            throw ErrorVuelo.servidor((try? JSONDecoder().decode(ErrorDeLaWeb.self, from: data))?.error ?? "No se pudo guardar el plan (\(code)).")
        }
        return try Self.leerEditor(data)
    }

    /// Con qué arranca el editor: en blanco, duplicando un plan o aplicándole el perfil de un avión.
    func formularioPlan(base: FormularioCrudo? = nil, avionId: String? = nil, duplicarDe: String? = nil) async throws -> (FormularioCrudo, [OficinaParaElegir]) {
        var pedido: [String: Any] = [:]
        if let base { pedido["formulario"] = base.valores }
        if let avionId { pedido["aircraftId"] = avionId }
        if let duplicarDe { pedido["duplicarDe"] = duplicarDe }
        let (data, code) = try await enviarCrudo("POST", Config.web.appending(path: "api/app/planes/formulario"), try JSONSerialization.data(withJSONObject: pedido))
        guard (200..<300).contains(code) else {
            throw ErrorVuelo.servidor((try? JSONDecoder().decode(ErrorDeLaWeb.self, from: data))?.error ?? "No se pudo armar el plan (\(code)).")
        }
        let todo = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (FormularioCrudo(valores: todo["formulario"] as? [String: Any] ?? [:]), (try? JSONDecoder().decode(ConOficinas.self, from: data))?.oficinas ?? [])
    }

    /// El plan de EANA con lo que el Mapa ya sabe (`{ruta}`): la ruta en formato OACI, el nivel, la salida en
    /// UTC y la alternativa. La duración y la autonomía vienen sugeridas, nunca llenadas.
    func formularioDesdeLaRuta(_ ruta: [String: Any], avionId: String?) async throws -> (FormularioCrudo, [OficinaParaElegir]) {
        var pedido: [String: Any] = ["ruta": ruta]
        if let avionId { pedido["aircraftId"] = avionId }
        let (data, code) = try await enviarCrudo("POST", Config.web.appending(path: "api/app/planes/formulario"), try JSONSerialization.data(withJSONObject: pedido))
        guard (200..<300).contains(code) else {
            throw ErrorVuelo.servidor((try? JSONDecoder().decode(ErrorDeLaWeb.self, from: data))?.error ?? "No se pudo armar el plan (\(code)).")
        }
        let todo = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (FormularioCrudo(valores: todo["formulario"] as? [String: Any] ?? [:]), (try? JSONDecoder().decode(ConOficinas.self, from: data))?.oficinas ?? [])
    }

    private static func leerEditor(_ data: Data) throws -> (PlanDetalle, FormularioCrudo, [OficinaParaElegir]) {
        let detalle = try Decodificar.json(PlanDetalle.self, data)
        let todo = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let oficinas = (try? JSONDecoder().decode(ConOficinas.self, from: data))?.oficinas ?? []
        return (detalle, FormularioCrudo(valores: todo["formulario"] as? [String: Any] ?? [:]), oficinas)
    }
}
