import Foundation

/// Lo que dice la voz en vuelo (0.13), escrito para el oído: las frecuencias dígito por dígito, las siglas
/// letra por letra y las distancias redondas. Puro y testeado; lo dice `Voz`.
enum Frases {
    private static let digitos = ["cero", "uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve"]

    /// "118.850" → "uno uno ocho decimal ocho cinco". nil si no es una frecuencia.
    static func frecuencia(_ mhz: String) -> String? {
        let n = mhz.prefix { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
        let p = n.split(separator: ".")
        guard p.count <= 2, let entero = p.first, entero.count == 3 else { return nil }
        var dec = p.count == 2 ? String(p[1]) : "0"
        while dec.count > 1, dec.hasSuffix("0") { dec.removeLast() }
        return "\(deletreado(String(entero))) decimal \(deletreado(dec))"
    }

    static func deletreado(_ n: String) -> String { n.compactMap { $0.wholeNumberValue.map { digitos[$0] } }.joined(separator: " ") }

    /// "ATZ SAN FERNANDO" → "A T Z San Fernando".
    static func nombre(_ s: String) -> String {
        s.split(separator: " ").map { p in
            let t = String(p)
            if ["ATZ", "CTR", "TMA", "VFR", "FIR", "VOR", "TWR", "APP"].contains(t.uppercased()) { return t.uppercased().map(String.init).joined(separator: " ") }
            // "I", "II": el sector se dice con número romano igual que se escribe.
            return t.count > 2 && t == t.uppercased() ? t.capitalized : t
        }.joined(separator: " ")
    }

    static func millas(_ nm: Double) -> String {
        let n = Int(nm.rounded())
        return n < 1 ? "menos de una milla" : n == 1 ? "una milla" : "\(n) millas"
    }

    private static func radio(_ distintivo: String, _ mhz: [String]) -> String {
        "\(nombre(distintivo))" + (mhz.first.flatMap(frecuencia).map { ", \($0)" } ?? "")
    }

    /// "En 3 millas entrás a la A T Z San Fernando. Torre San Fernando, uno uno nueve decimal cero."
    static func espacio(_ a: AvisoEspacio) -> String {
        "En \(millas(a.distanciaNm)) entrás a la \(nombre(a.nombre))." + (a.dependencia.map { " \(radio($0.distintivo, $0.mhz))." } ?? "")
            + (a.condicionVertical.map { " \($0.prefix(1).uppercased() + $0.dropFirst().replacingOccurrences(of: " ft", with: " pies"))." } ?? "")
    }

    static func frecuenciaNueva(_ d: Dependencia) -> String? {
        if d.tipo == .claseG { return "Fuera de espacio controlado." }
        return d.mhz.first.flatMap(frecuencia).map { "Ahora, \(nombre(d.distintivo)), \($0)." }
    }

    /// Al pasar un punto: el que viene, con la distancia y el rumbo.
    static func proximo(_ p: PuntoRuta, nm: Double, rumbo: Double) -> String {
        let r = Int(rumbo.rounded()) % 360
        return "Próximo punto, \(lugar(p)). \(millas(nm).prefix(1).uppercased() + millas(nm).dropFirst()), rumbo \(deletreado(String(format: "%03d", r)))."
    }

    /// Un minuto antes de empezar a bajar.
    static func bajar(_ g: Descenso.Guia, en p: PuntoRuta) -> String {
        (g.faltaMin < 0.4 ? "Empezá a bajar" : "En un minuto empezá a bajar") + " a \(EnVuelo.miles(g.objetivoFt)) pies, para \(lugar(p))."
    }

    static func lugar(_ p: PuntoRuta) -> String {
        if !p.nombre.isEmpty, !["Posición", "Punto significativo"].contains(p.nombre) { return nombre(p.nombre.count > 3 ? p.nombre : p.codigo) }
        return p.codigo.contains("/") || p.codigo.isEmpty ? "el punto marcado" : p.codigo.capitalized
    }
}
