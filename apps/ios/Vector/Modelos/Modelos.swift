import Foundation

/// `/api/app/inicio` de la web: lo mismo que dibuja su inicio, ya calculado (`lib/inicio.ts`).
struct Inicio: Decodable {
    let nombre: String
    let alumno: Bool
    let estado: EstadoPiloto?
    let carrera: Carrera?
    let licencia: Licencia?
    let queda: Queda?
    let fajas: [Faja]
    let chequeo: [ItemChequeo]
    let pendientesDdjj: Int
    let vuelosVolados: Int
    let servidoEn: String
}

/// `pilotStatus` de la web, con la sección de la RAAC que lo dice.
struct EstadoPiloto: Decodable {
    let estado: String
    let puede: String
    let paraVolver: String?
    let seccion: String
    let detalle: String?

    /// "No sé" no es "no hay" (invariante 2): sin datos no se pinta de verde ni de rojo.
    var tono: Tono {
        switch estado {
        case "vigente": return .ok
        case "datos_no_disponibles": return .neutro
        default: return .mal
        }
    }
}

enum Tono: String, Decodable {
    case ok, aviso, mal, neutro
}

struct Carrera: Decodable {
    let total: Double
    let ultimos30: Double
    let pic: Double
    let noche: Double
    let imc: Double
    let aterrizajes: Int
    let vuelos: Int
}

struct Licencia: Decodable {
    let meta: String
    let seccion: String
    let requisitos: [Requisito]
    let faltan: Double
}

struct Requisito: Decodable, Identifiable {
    let clave: String
    let label: String
    let actual: Double
    let objetivo: Double
    let unidad: String
    let esHoras: Bool
    var id: String { clave }
    var completo: Bool { actual >= objetivo }
}

/// Pack de horas o saldo con la escuela: los campos de los dos modos, opcionales.
struct Queda: Decodable {
    let modo: String
    let restan: Double?
    let total: Double?
    let detalle: String?
    let alcanza: String?
    let poco: Bool?
    let saldo: Double?
    let saldoTexto: String?
    let mes: String?
    let porHora: String?
    let alcanzaHoras: String?
}

struct Faja: Decodable, Identifiable {
    let id: String
    let tipo: String
    let fecha: String
    let ruta: String
    let matricula: String
    let modelo: String
    let horas: String
}

struct ItemChequeo: Decodable, Identifiable {
    let etiqueta: String
    let valor: String
    let tono: Tono
    /// La fecha de vencimiento de un documento (`YYYY-MM-DD`), para el widget de vencimientos.
    let vence: String?
    var id: String { etiqueta }
}

/// Un renglón del libro (`/flights/history` del backend).
struct Vuelo: Decodable, Identifiable, Hashable {
    let id: String
    let date: String
    let route: String
    let duration: Double
    let landings: Int
    let takeoff: String
    let landing: String
    let aircraft_id: String?
    let purpose: String?
    let remarks: String?
    let pic_day_loc: Double?
    let pic_day_tra: Double?
    let pic_night_loc: Double?
    let pic_night_tra: Double?
    let sic_day_loc: Double?
    let sic_day_tra: Double?
    let sic_night_loc: Double?
    let sic_night_tra: Double?
    let imc_pil: Double?
    let capota: Double?
    let sim_instructor: Double?
    let sim_pil_en_inst: Double?
    let cad_estado: String?

    /// Dos columnas viajan con el nombre de la planilla original (alias del modelo `Flight`).
    enum CodingKeys: String, CodingKey {
        case id, date, route, duration, landings, takeoff, landing, aircraft_id, purpose, remarks
        case pic_day_loc, pic_day_tra, pic_night_loc, pic_night_tra
        case sic_day_loc, sic_day_tra, sic_night_loc, sic_night_tra
        case imc_pil = "IMC Pil"
        case capota = "Capota"
        case sim_instructor = "Sim Instructor"
        case sim_pil_en_inst = "Sim Pil en Inst"
        case cad_estado
    }

    /// "SADF → SADM", o el lugar solo si es un local.
    var rutaTexto: String {
        let partes = route.split(whereSeparator: { $0 == "-" || $0 == " " || $0 == "/" }).map(String.init).filter { !$0.isEmpty }
        guard let o = partes.first else { return route }
        guard let d = partes.last, d != o else { return o }
        return "\(o) → \(d)"
    }

    /// Las horas se cargan y se muestran en UTC, como en la web (`FlightCard`).
    static func horaUtc(_ iso: String) -> String {
        guard iso.count >= 16 else { return "—" }
        let i = iso.index(iso.startIndex, offsetBy: 11)
        return String(iso[i..<iso.index(i, offsetBy: 5)])
    }

    private static let meses = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
    /// "2026-12-04" → "4 dic 2026", sin pasar por zonas horarias: es la fecha del libro.
    var fechaTexto: String {
        let p = date.prefix(10).split(separator: "-")
        guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]), (1...12).contains(m) else { return date }
        return "\(d) \(Vuelo.meses[m - 1]) \(p[0])"
    }
    /// "4 dic", para las filas (el año ya está en el encabezado del mes).
    var fechaCorta: String {
        let p = date.prefix(10).split(separator: "-")
        guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]), (1...12).contains(m) else { return date }
        return "\(d) \(Vuelo.meses[m - 1])"
    }
    /// Salida y llegada iguales (o un solo lugar): un local.
    var esLocal: Bool { !rutaTexto.contains("→") }
    var mesClave: String { String(date.prefix(7)) }
    static func mesTexto(_ clave: String) -> String {
        let p = clave.split(separator: "-")
        guard p.count == 2, let m = Int(p[1]), (1...12).contains(m) else { return clave }
        let nombres = ["Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio", "Julio", "Agosto", "Septiembre", "Octubre", "Noviembre", "Diciembre"]
        return "\(nombres[m - 1]) \(p[0])"
    }
}

struct PaginaVuelos: Decodable {
    let items: [Vuelo]
    let total: Int
}

struct Avion: Decodable, Identifiable {
    let id: String
    let registration: String
    let icao: String?
    let type: String?
    let is_simulator: Bool?
    /// Del Hangar, para el tiempo y el combustible de la ruta.
    let cruise_tas_kt: Double?
    let fuel_burn_lph: Double?
    /// Herramientas (0.11): el tanque, la checklist asignada y los datos del manual para peso y balanceo.
    let fuel_capacity_l: Double?
    let checklist_id: String?
    let peso_balanceo: Tolerante<PerfilPB>?
    var perfilPB: PerfilPB? { peso_balanceo?.valor }
}

struct Perfil: Decodable {
    let first_name: String?
    let last_name: String?
    let handle: String?
    let license_type: String?
    let license_number: String?
}
