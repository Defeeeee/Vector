import Foundation

/// Lo último que la app leyó del inicio (`/api/app/inicio`), guardado en el App Group para que los
/// widgets lo muestren sin pedir nada: no tienen el token ni deben tenerlo. Es una foto, no un
/// cálculo: el widget dice de cuándo es y, si es vieja, no afirma nada (invariante 2: "no sé" no
/// es "no hay").
struct Instantanea: Codable, Equatable {
    /// "ok", "aviso", "mal" o "neutro", como `EstadoPiloto.tono`.
    var tono: String
    /// "Podés volar como piloto al mando…", tal cual lo escribe la web.
    var puede: String?
    var seccion: String?
    var horasTotales: Double?
    var ultimos30: Double?
    var vuelos: Int?
    /// "Te faltan 31,3 h para la PCA" o el saldo del pack, ya armado por la app.
    var queda: String?
    var leidaEn: Date

    // Desde los widgets de la 0.11 (opcionales: una foto vieja se sigue leyendo).
    var licencia: FotoLicencia? = nil
    var vencimientos: [FotoVencimiento]? = nil
    var pack: FotoPack? = nil
    var vuelosRecientes: [FotoVuelo]? = nil
    /// El aeródromo de donde más salís en los últimos vuelos (OACI), para el widget del clima.
    var aerodromo: String? = nil

    static let grupo = "group.ar.vectoraero.ios"
    private static let clave = "instantanea-inicio"

    /// Pasadas 24 h, el widget no dice si podés volar: la foto puede haber cambiado.
    var vieja: Bool { Date.now.timeIntervalSince(leidaEn) > 24 * 3600 }

    static func leer() -> Instantanea? {
        guard let d = UserDefaults(suiteName: grupo)?.data(forKey: clave) else { return nil }
        return try? JSONDecoder().decode(Instantanea.self, from: d)
    }

    func guardar() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.grupo)?.set(d, forKey: Self.clave)
    }

    static func borrar() { UserDefaults(suiteName: grupo)?.removeObject(forKey: clave) }

    /// "hace 3 h", "ayer": de cuándo es la foto, para decirlo cuando ya no es de hoy.
    var deCuando: String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.unitsStyle = .short
        return f.localizedString(for: leidaEn, relativeTo: .now)
    }

    /// "1.234,5"
    static func horas(_ h: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return f.string(from: NSNumber(value: h)) ?? String(h)
    }
}

/// El camino a la PPA o la PCA (`licencia` del inicio): los requisitos tal cual los cuenta el server.
struct FotoLicencia: Codable, Equatable {
    var meta: String
    var seccion: String
    var faltan: Double
    var requisitos: [FotoRequisito]

    /// El de las horas totales (el que más se mira), o el primero de horas.
    var principal: FotoRequisito? { requisitos.first { $0.clave == "total" } ?? requisitos.first { $0.esHoras } }
}

struct FotoRequisito: Codable, Equatable, Identifiable {
    var clave: String
    var label: String
    var actual: Double
    var objetivo: Double
    var esHoras: Bool
    var id: String { clave }
    var fraccion: Double { objetivo > 0 ? min(1, max(0, actual / objetivo)) : 0 }
    var completo: Bool { actual >= objetivo }
}

/// Un documento que vence (CMA, licencia, habilitaciones) o la experiencia reciente.
struct FotoVencimiento: Codable, Equatable, Identifiable {
    var etiqueta: String
    /// "34 d", "Vencido", "Al día": lo que escribió el server al leer.
    var valor: String
    var tono: String
    /// `YYYY-MM-DD`; sin fecha (la experiencia reciente) se muestra `valor`.
    var vence: String?
    var id: String { etiqueta }

    var fecha: Date? {
        guard let v = vence, v.count >= 10 else { return nil }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(v.prefix(10)))
    }

    /// Los días que faltan contados hoy, en hora argentina (la fecha no cambia aunque la foto envejezca).
    func dias(_ ahora: Date = .now) -> Int? {
        guard let fecha else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")!
        return cal.dateComponents([.day], from: cal.startOfDay(for: ahora), to: cal.startOfDay(for: fecha)).day
    }

    /// "Vence hoy", "34 días", "Vencido hace 3 días".
    func texto(_ ahora: Date = .now) -> String {
        guard let d = dias(ahora) else { return valor }
        if d < 0 { return d == -1 ? "Venció ayer" : "Vencido hace \(-d) días" }
        if d == 0 { return "Vence hoy" }
        if d == 1 { return "Vence mañana" }
        if d > 90 { return "\(Int((Double(d) / 30).rounded())) meses" }
        return "\(d) días"
    }

    /// El color con los días de hoy: lo mismo que `documentStatus` de la web (60 días aviso, 7 crítico).
    func tonoHoy(_ ahora: Date = .now) -> String {
        guard let d = dias(ahora) else { return tono }
        if d < 0 || d <= 7 { return "mal" }
        if d <= 60 { return "aviso" }
        return "ok"
    }
}

/// El pack de horas o el saldo con la escuela.
struct FotoPack: Codable, Equatable {
    var modo: String
    var restan: Double?
    var total: Double?
    var detalle: String?
    var alcanza: String?
    var poco: Bool?
    var saldoTexto: String?
    var alcanzaHoras: String?
    var mes: String?
    var esSaldo: Bool { modo == "saldo" }
}

/// Un renglón de los últimos vuelos, ya escrito por el server ("08 DIC", "SADF → SADM", "1,2").
struct FotoVuelo: Codable, Equatable, Identifiable {
    var id: String
    var tipo: String
    var fecha: String
    var ruta: String
    var matricula: String
    var horas: String
}
