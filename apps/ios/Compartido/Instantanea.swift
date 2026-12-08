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
