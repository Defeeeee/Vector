import Foundation
import UIKit

/// El Hangar y las firmas del libro (Fase 5 del plan 12), **ya armados por la web**
/// (`/api/app/hangar`, `/api/app/firmas`; `lib/hangar-app.ts`, `lib/firmas-app.ts`): la app no
/// repite qué ve el alumno, no formatea fechas ni conoce la lista de cargos del CAD. Las escrituras
/// son las mismas server actions de la web, que revalidan sus pantallas.
///
/// Los aviones de acá son `AvionDelHangar` y no `Avion` (`Modelos.swift`): `Avion` es lo que el
/// backend devuelve en `/aircraft` y lo usan el plan, el Mapa y Registrar vuelo; éste es el que
/// arma la web para editar, con los nombres de la app y el dato de incompleto.

// MARK: - Hangar

struct Hangar: Decodable {
    struct PerfilPiloto: Decodable {
        let id: String?
        let nombre: String
        let apellido: String
        let licencia: String
        let licenciaNumero: String?
        let legajo: String?
        let fechaPpa: String?
        let fechaPpaTexto: String
        /// Si al dejar de ser alumno se pide la fecha de la PPA (lo decide la web, `ProfileForm`).
        let pideFechaPpa: Bool
    }
    struct Cma: Decodable {
        let vence: String
        let venceTexto: String
        let tono: Tono
        let detalle: String
    }
    struct Opcion: Decodable, Hashable {
        let valor: String
        let etiqueta: String
    }

    let alumno: Bool
    let perfil: PerfilPiloto
    let cma: Cma?
    let aviones: [AvionDelHangar]
    let incompletos: [String]
    /// `nil` para el alumno: no lleva libro.
    let libros: [LibroDelHangar]?
    /// Sólo el alumno: sus horas de antes con el desglose de la PPA.
    let horasDeAntes: HorasDeAntesAlumno?
    let packs: [PackDeHoras]
    let opcionesLicencia: [Opcion]
    let categorias: [Opcion]
}

struct AvionDelHangar: Decodable, Identifiable, Hashable {
    let id: String
    let matricula: String
    let modelo: String
    let icao: String
    let categoria: String
    let simulador: Bool
    let tas: Double?
    let consumo: Double?
    let tanque: Double?
    let potencia: Double?
    /// Traído del libro importado sin tipo OACI ni categoría (migración 059).
    let incompleto: Bool
    let checklist: String?
}

/// Las horas que el piloto trae de su libro de papel (`opening_*`), con las claves del backend.
struct AperturaLibro: Codable, Hashable {
    var landings: Double = 0
    var pic_day_loc: Double = 0
    var pic_day_tra: Double = 0
    var pic_night_loc: Double = 0
    var pic_night_tra: Double = 0
    var sic_day_loc: Double = 0
    var sic_day_tra: Double = 0
    var sic_night_loc: Double = 0
    var sic_night_tra: Double = 0
    var imc_pil: Double = 0
    var imc_cop: Double = 0
    var capota: Double = 0
}

struct LibroDelHangar: Decodable, Identifiable, Hashable {
    let id: String
    let nombre: String
    let descripcion: String?
    let principal: Bool
    let vuelos: Int?
    let renglones: Int
    let apertura: AperturaLibro
    /// Los tiempos de vuelo de la apertura, sumados por la web.
    let totalApertura: Double
}

/// Las horas de antes del alumno (`logbooks.apertura_ppa`), contra la RAAC 61.520(a).
struct HorasDeAntesAlumno: Codable, Hashable {
    var doble_mando: Double = 0
    var solo: Double = 0
    var solo_travesia: Double = 0
    var instruccion_nocturna: Double = 0
    var aterrizajes_nocturnos: Int = 0
    var travesia_larga: Bool = false
}

struct PackDeHoras: Decodable, Identifiable, Hashable {
    let id: String
    let nombre: String
    let total: Double
    let restan: Double
    let activo: Bool
    let avionIds: [String]
    let matriculas: String
    /// `AAAA-MM-DD`.
    let inicio: String?
    let inicioTexto: String
}

// MARK: - Firmas del libro

struct FirmasDelLibro: Decodable {
    struct Sello: Decodable, Identifiable, Hashable {
        let id: String
        let etiqueta: String
        let cargo: String?
        let autoridadId: Int?
        let png: String
    }
    struct Persona: Decodable, Identifiable, Hashable {
        let id: String
        let nombre: String
        let licencia: String?
        let cargo: String?
        let autoridadId: Int?
        let automatica: Bool
        let png: String
        let alias: [String]
        let vuelos: Int
        let sellos: [Sello]
    }
    struct Constancia: Decodable, Identifiable, Hashable {
        let id: String
        let vueloId: String
        let vuelo: String
        let png: String
    }
    struct VueloElegible: Decodable, Identifiable, Hashable {
        let id: String
        let texto: String
    }
    struct Libro: Decodable, Identifiable, Hashable {
        let id: String
        let nombre: String
        let principal: Bool
    }
    struct Cargo: Decodable, Identifiable, Hashable {
        let id: Int
        let nombre: String
    }

    let alumno: Bool
    let titular: String?
    let personas: [Persona]
    let vuelosParaAsociar: Int
    let sinCertificante: Int
    let constancias: [Constancia]
    let vuelos: [VueloElegible]
    let libros: [Libro]
    let cargos: [Cargo]
}

/// La foto ya limpia (`/api/app/firmas/limpiar`): PNG transparente en data URL.
struct FirmaLimpia: Decodable, Equatable {
    let png: String
    let ancho: Int
    let alto: Int
}

/// Cómo se limpia una foto: lo mismo que los controles de `CapturaFirma` en la web.
struct OpcionesLimpieza: Equatable {
    /// "firma" (el trazo solo, hasta 800 px) o "dorso" (la firma con sello, conserva colores, hasta 1200 px).
    var modo: String
    var ajuste: Double = 0
    var colores: Bool
    var tinta: String = "azul"
    var giros: Int = 0

    init(modo: String) {
        self.modo = modo
        colores = modo == "dorso"
    }
}

private struct ErrorDeLaWebH: Decodable { let error: String? }

enum ErrorHangar: LocalizedError {
    case servidor(String)
    var errorDescription: String? { if case .servidor(let m) = self { return m }; return nil }
}

extension Sesion {
    private var hangarURL: URL { Config.web.appending(path: "api/app/hangar") }
    private var firmasURL: URL { Config.web.appending(path: "api/app/firmas") }

    func hangar() async throws -> Hangar {
        try Decodificar.json(Hangar.self, try await pedir(hangarURL))
    }

    /// Una acción del Hangar (`{ accion, ... }`): perfil, avion, avion-borrar, pack, pack-borrar,
    /// libro, libro-borrar, horas-alumno. Lo que cambia el inicio lo vuelve a pedir.
    func accionHangar(_ accion: String, _ datos: [String: Any?] = [:]) async throws {
        try await postear(hangarURL, accion, datos, "No se pudo guardar")
        libroCambio()
    }

    func firmasDelLibro() async throws -> FirmasDelLibro {
        try Decodificar.json(FirmasDelLibro.self, try await pedir(firmasURL))
    }

    /// titular, persona, persona-editar, persona-borrar, sello, sello-borrar, constancia, constancia-borrar.
    func accionFirmas(_ accion: String, _ datos: [String: Any?] = [:]) async throws {
        try await postear(firmasURL, accion, datos, "No se pudo guardar")
    }

    /// Manda la foto (JPEG) a limpiar a la web, con el mismo código que usa el navegador. No guarda nada.
    func limpiarFirma(_ jpeg: Data, _ op: OpcionesLimpieza) async throws -> FirmaLimpia {
        let cuerpo: [String: Any] = [
            "foto": jpeg.base64EncodedString(), "modo": op.modo, "ajuste": op.ajuste,
            "colores": op.colores, "tinta": op.tinta, "giros": op.giros,
        ]
        let (data, code) = try await enviarCrudo("POST", firmasURL.appending(path: "limpiar"), try JSONSerialization.data(withJSONObject: cuerpo))
        guard (200..<300).contains(code) else {
            throw ErrorHangar.servidor((try? JSONDecoder().decode(ErrorDeLaWebH.self, from: data))?.error ?? "No se pudo limpiar la foto (\(code)).")
        }
        return try Decodificar.json(FirmaLimpia.self, data)
    }

    /// El libro de vuelo en PDF (`/api/bitacora/libro-anac`, el mismo de la web), a un temporal.
    func libroEnPdf(libroId: String?, firma: Bool, certificaciones: Bool, dorsos: Bool, nombre: String) async throws -> URL {
        var c = URLComponents(url: Config.web.appending(path: "api/bitacora/libro-anac"), resolvingAgainstBaseURL: false)!
        var q: [URLQueryItem] = []
        if let libroId { q.append(.init(name: "libro", value: libroId)) }
        if firma { q.append(.init(name: "firma", value: "1")) }
        if certificaciones { q.append(.init(name: "certificaciones", value: "1")) }
        if dorsos { q.append(.init(name: "dorsos", value: "1")) }
        c.queryItems = q.isEmpty ? nil : q
        let (data, code) = try await enviar("GET", c.url!)
        guard code == 200 else {
            throw ErrorHangar.servidor((try? JSONDecoder().decode(ErrorDeLaWebH.self, from: data))?.error ?? "No se pudo armar el libro (\(code)).")
        }
        let limpio = nombre.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appending(path: "\(limpio).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    private func postear(_ url: URL, _ accion: String, _ datos: [String: Any?], _ falla: String) async throws {
        var cuerpo: [String: Any] = ["accion": accion]
        for (k, v) in datos { if let v { cuerpo[k] = v } }
        let (data, code) = try await enviarCrudo("POST", url, try JSONSerialization.data(withJSONObject: cuerpo))
        guard (200..<300).contains(code) else {
            throw ErrorHangar.servidor((try? JSONDecoder().decode(ErrorDeLaWebH.self, from: data))?.error ?? "\(falla) (\(code)).")
        }
    }
}

/// Un PNG en data URL (lo que guardan las firmas) como imagen.
enum ImagenDeFirma {
    static func desde(_ dataURL: String) -> UIImage? {
        guard let coma = dataURL.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(dataURL[dataURL.index(after: coma)...])).flatMap(UIImage.init(data:))
    }

    /// La foto lista para mandar: derecha (sin EXIF), con el lado mayor en 1400 px como `CapturaFirma`, en JPEG.
    static func paraMandar(_ foto: UIImage) -> Data? {
        let lado: CGFloat = 1400
        let esc = min(1, lado / max(foto.size.width, foto.size.height))
        let tam = CGSize(width: (foto.size.width * esc).rounded(), height: (foto.size.height * esc).rounded())
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        let img = UIGraphicsImageRenderer(size: tam, format: formato).image { _ in foto.draw(in: CGRect(origin: .zero, size: tam)) }
        return img.jpegData(compressionQuality: 0.85)
    }

    /// Una imagen ya armada (el trazo dibujado) como data URL PNG.
    static func dataURL(_ img: UIImage) -> String? {
        img.pngData().map { "data:image/png;base64,\($0.base64EncodedString())" }
    }
}
