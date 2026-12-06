import Foundation

/// Lo puro de cargar un renglón del libro, gemelo de la web:
/// - la duración en décimas: `calculateFlightDuration` de `lib/utils.ts`;
/// - la hora local y la UTC: `correrReloj`, `aUtc`, `aLocal` de `lib/horarios.ts` (Argentina, UTC−3);
/// - los horarios que se guardan: `horariosDelVuelo` (la fecha del renglón con la hora UTC; si
///   aterriza "antes" de despegar, es al día siguiente);
/// - la hora tipeada: `normalizarHoraTipeada` ("905" y "9:05" son "09:05").
enum Libro {
    static let husoArgentina = -3

    /// "HH:MM" válida.
    static func esHora(_ s: String) -> Bool {
        s.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }

    /// Lo que el piloto tipeó, a "HH:MM" (o tal cual, si no se puede leer).
    static func normalizarHora(_ texto: String) -> String {
        let limpio = texto.trimmingCharacters(in: .whitespaces)
        if limpio.isEmpty { return "" }
        let digitos = limpio.filter(\.isNumber)
        if digitos.count < 3 { return limpio }
        let h = String(digitos.dropLast(2)), m = String(digitos.suffix(2))
        return (h.count == 1 ? "0" + h : h) + ":" + m
    }

    static func correrReloj(_ hhmm: String, _ horas: Int) -> String {
        guard esHora(hhmm) else { return hhmm }
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        let h = (((p[0] + horas) % 24) + 24) % 24
        return String(format: "%02d:%02d", h, p[1])
    }

    static func aUtc(_ local: String) -> String { correrReloj(local, -husoArgentina) }
    static func aLocal(_ utc: String) -> String { correrReloj(utc, husoArgentina) }

    /// Horas del libro, en décimas, con la tabla de la web (3 a 8 minutos son .1, etc.).
    static func duracion(_ salida: String, _ llegada: String) -> Double {
        guard esHora(salida), esHora(llegada) else { return 0 }
        let s = salida.split(separator: ":").compactMap { Int($0) }, l = llegada.split(separator: ":").compactMap { Int($0) }
        var total = (l[0] * 60 + l[1]) - (s[0] * 60 + s[1])
        if total < 0 { total += 24 * 60 }
        let horas = total / 60, mins = total % 60
        let decimal: Double
        switch mins {
        case 3...8: decimal = 0.1
        case 9...14: decimal = 0.2
        case 15...20: decimal = 0.3
        case 21...26: decimal = 0.4
        case 27...33: decimal = 0.5
        case 34...39: decimal = 0.6
        case 40...45: decimal = 0.7
        case 46...51: decimal = 0.8
        case 52...57: decimal = 0.9
        case 58...60: decimal = 1.0
        default: decimal = 0
        }
        return Double(horas) + decimal
    }

    /// `takeoff` y `landing` como los guarda la web: "2026-12-06T14:05:00Z".
    static func horarios(fecha: String, salidaUtc: String, llegadaUtc: String) -> (takeoff: String, landing: String)? {
        let s = normalizarHora(salidaUtc), l = normalizarHora(llegadaUtc)
        guard esHora(s), esHora(l) else { return nil }
        let f = ISO8601DateFormatter()
        guard let despegue = f.date(from: "\(fecha)T\(s):00Z"), var aterrizaje = f.date(from: "\(fecha)T\(l):00Z") else { return nil }
        if aterrizaje <= despegue { aterrizaje.addTimeInterval(86_400) }
        return (f.string(from: despegue), f.string(from: aterrizaje))
    }

    /// La fecha de hoy en Argentina, "2026-12-06".
    static func hoy(_ ahora: Date = .now) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: ahora)
    }

    /// La ruta de una sesión de simulador: texto corto en mayúsculas, sin guiones (`normalizarRutaSimulador`).
    static func rutaSimulador(_ texto: String) -> String {
        let t = texto.uppercased().replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? "LOCAL" : String(t.prefix(20))
    }

    /// Las finalidades del CAD, las mismas del formulario de la web (`PURPOSE_OPTIONS`).
    static let finalidades: [(String, String)] = [
        ("ACR", "Acrobacia"), ("ADAP", "Adaptación"), ("AER", "Aeroaplicación"),
        ("CI", "Combate contra incendios"), ("ENT", "Entrenamiento"), ("EXA", "Examen"),
        ("FOR", "Formación"), ("FOT", "Fotografía"), ("I", "Instructor (imparte instrucción)"),
        ("INST", "Instrucción (recibe instrucción)"), ("IP", "Inspector"), ("LA", "Línea aérea (RAAC 121)"),
        ("LP", "Lanzamiento de paracaidistas"), ("N", "Transporte no regular (RAAC 135)"),
        ("PA", "Prueba de aeronaves"), ("READ", "Readaptación"), ("RP", "Remolque de planeadores"),
        ("SAN", "Sanitario"), ("TA", "Trabajo aéreo"), ("TAXI", "Taxi aéreo"), ("VO", "Vuelo oficial"),
        ("VP", "Vuelo privado"),
    ]

    /// Las ocho columnas de piloto y copiloto, en el orden del libro.
    static let columnas: [(clave: String, nombre: String)] = [
        ("pic_day_loc", "Piloto · día · local"), ("pic_day_tra", "Piloto · día · travesía"),
        ("pic_night_loc", "Piloto · noche · local"), ("pic_night_tra", "Piloto · noche · travesía"),
        ("sic_day_loc", "Copiloto · día · local"), ("sic_day_tra", "Copiloto · día · travesía"),
        ("sic_night_loc", "Copiloto · noche · local"), ("sic_night_tra", "Copiloto · noche · travesía"),
    ]

    /// El reparto simple: todo en el rol, de día lo que no fue de noche, local o travesía según la ruta.
    static func reparto(total: Double, noche: Double, copiloto: Bool, travesia: Bool) -> [String: Double] {
        let rol = copiloto ? "sic" : "pic", tipo = travesia ? "tra" : "loc"
        let n = min(max(noche, 0), total)
        var r: [String: Double] = [:]
        let dia = ((total - n) * 10).rounded() / 10
        if dia > 0 { r["\(rol)_day_\(tipo)"] = dia }
        if n > 0 { r["\(rol)_night_\(tipo)"] = n }
        return r
    }
}

/// El cuerpo de `POST /flights` y `PATCH /flights/{id}` (`FlightCreate`/`FlightUpdate` del backend).
/// Las columnas vacías van como `null` a propósito: en un PATCH borran lo que había.
struct VueloParaGuardar: Encodable {
    var aircraft_id: String
    var date: String
    var route: String
    var landings: Int
    var duration: Double
    var takeoff: String
    var landing: String
    var columnas: [String: Double]
    var imcPil: Double?
    var capota: Double?
    var simInstructor: Double?
    var simPilEnInst: Double?
    var purpose: String
    var remarks: String?
    /// Sólo al crear: el mismo alta dos veces es un solo vuelo (migración 058).
    var clave_cliente: String?

    private struct Clave: CodingKey {
        var stringValue: String
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Clave.self)
        try c.encode(aircraft_id, forKey: Clave("aircraft_id"))
        try c.encode(date, forKey: Clave("date"))
        try c.encode(route, forKey: Clave("route"))
        try c.encode(landings, forKey: Clave("landings"))
        try c.encode(duration, forKey: Clave("duration"))
        try c.encode(takeoff, forKey: Clave("takeoff"))
        try c.encode(landing, forKey: Clave("landing"))
        for col in Libro.columnas {
            if let v = columnas[col.clave], v > 0 { try c.encode(v, forKey: Clave(col.clave)) } else { try c.encodeNil(forKey: Clave(col.clave)) }
        }
        func opcional(_ v: Double?, _ k: String) throws {
            if let v, v > 0 { try c.encode(v, forKey: Clave(k)) } else { try c.encodeNil(forKey: Clave(k)) }
        }
        try opcional(imcPil, "IMC Pil")
        try opcional(capota, "Capota")
        try opcional(simInstructor, "Sim Instructor")
        try opcional(simPilEnInst, "Sim Pil en Inst")
        try c.encode(purpose, forKey: Clave("purpose"))
        if let r = remarks, !r.isEmpty { try c.encode(r, forKey: Clave("remarks")) } else { try c.encodeNil(forKey: Clave("remarks")) }
        if let k = clave_cliente { try c.encode(k, forKey: Clave("clave_cliente")) }
    }
}
