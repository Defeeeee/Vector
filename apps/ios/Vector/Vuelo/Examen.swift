import Foundation

/// La navegación de examen (0.16): el piloto la calcula a mano —carta, plotter y computador— y esto la corrige.
/// Además de si está bien, busca **de dónde salió** el número: la variación para el otro lado, el viento al revés,
/// la TAS en vez de la GS. Y si un error viene de antes, lo que sigue bien calculado no cuenta como otro error.
///
/// Es una práctica: las tolerancias son de Vector, no de la norma ni de una mesa examinadora.
enum Examen {
    enum Campo: String, CaseIterable, Codable {
        case distancia, derrota, rumbo, gs, tiempo, litros
        var nombre: String {
            switch self {
            case .distancia: "Distancia"; case .derrota: "Derrota magnética"; case .rumbo: "Rumbo magnético"
            case .gs: "GS"; case .tiempo: "Tiempo"; case .litros: "Combustible"
            }
        }
        var unidad: String {
            switch self { case .distancia: "NM"; case .derrota, .rumbo: "°"; case .gs: "kt"; case .tiempo: "min"; case .litros: "L" }
        }
    }

    struct Tramo: Codable, Equatable { var desde: PuntoRuta; var hasta: PuntoRuta; var variacionW: Double }
    struct Ejercicio: Codable, Equatable {
        var tramos: [Tramo]
        var tasKt: Double
        var consumoLph: Double
        /// Verdadero y de dónde viene, como lo da el pronóstico en altura.
        var viento: Viento
    }

    struct Solucion: Equatable {
        var nm: Double, derrotaT: Double, derrotaM: Double
        /// Positiva a la derecha.
        var correccion: Double
        var rumboM: Double, gs: Double, minutos: Double, litros: Double
        func valor(_ c: Campo) -> Double {
            switch c { case .distancia: nm; case .derrota: derrotaM; case .rumbo: rumboM; case .gs: gs; case .tiempo: minutos; case .litros: litros }
        }
    }

    enum Nota: Equatable { case bien, arrastre(String), mal(String?), vacio
        var suma: Bool { switch self { case .bien, .arrastre: true; default: false } }
    }

    /// nil si con ese viento no se puede seguir la derrota.
    static func resolver(_ t: Tramo, _ e: Ejercicio) -> Solucion? {
        let nm = Nav.distanciaNm(t.desde.punto, t.hasta.punto), dt = Nav.rumboVerdadero(t.desde.punto, t.hasta.punto)
        guard e.tasKt > 0, let gs = e.viento.gs(tas: e.tasKt, derrotaT: dt) else { return nil }
        let c = deriva(e, dt), min = nm / gs * 60
        return .init(nm: nm, derrotaT: dt, derrotaM: Nav.aMagnetico(dt, t.variacionW), correccion: c,
                     rumboM: Nav.aMagnetico(dt + c, t.variacionW), gs: gs, minutos: min, litros: min / 60 * e.consumoLph)
    }

    private static func deriva(_ e: Ejercicio, _ derrotaT: Double) -> Double {
        asin(e.viento.velocidad * sin((e.viento.direccion - derrotaT) * .pi / 180) / e.tasKt) * 180 / .pi
    }

    // MARK: corregir

    static let textoTolerancias = "Se aceptan ±1 NM o 3 %, ±3°, ±3 kt, ±1 min y ±1 L o 5 %. Son de Vector, para practicar: las del examen las pone quien te examina."

    static func tolerancia(_ c: Campo, _ valor: Double) -> Double {
        switch c {
        case .distancia: max(1, valor * 0.03)
        case .derrota, .rumbo, .gs: 3
        case .tiempo: 1
        case .litros: max(1, valor * 0.05)
        }
    }

    private static func cerca(_ c: Campo, _ a: Double, _ b: Double) -> Bool {
        let d = c == .derrota || c == .rumbo ? abs(giro(a - b)) : abs(a - b)
        // Lo escrito va redondeado: medio de más no es un error.
        return d <= tolerancia(c, b) + 0.5
    }
    /// −180…180.
    static func giro(_ g: Double) -> Double { let x = (g.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360); return x > 180 ? x - 360 : x }

    /// "12,5" o "0:12" (sólo el tiempo). nil si no es un número.
    static func leer(_ s: String, _ c: Campo) -> Double? {
        let x = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if c == .tiempo, let i = x.firstIndex(of: ":") {
            guard let h = Double(x[..<i]), let m = Double(x[x.index(after: i)...]), m < 60, h >= 0, m >= 0 else { return nil }
            return h * 60 + m
        }
        return Double(x).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    static func corregir(_ t: Tramo, _ e: Ejercicio, _ escrito: [Campo: Double]) -> [Campo: Nota] {
        guard let s = resolver(t, e) else { return [:] }
        var out: [Campo: Nota] = [:]
        for c in Campo.allCases {
            guard let v = escrito[c] else { out[c] = .vacio; continue }
            if cerca(c, v, s.valor(c)) { out[c] = .bien; continue }
            if let a = arrastrado(c, t, e, s, escrito), cerca(c, v, a.0) { out[c] = .arrastre(a.1); continue }
            out[c] = .mal(porQue(c, v, t, e, s))
        }
        return out
    }

    /// Lo que tendría que dar con los números anteriores del propio piloto.
    private static func arrastrado(_ c: Campo, _ t: Tramo, _ e: Ejercicio, _ s: Solucion, _ x: [Campo: Double]) -> (Double, String)? {
        switch c {
        case .rumbo: return x[.derrota].map { (Nav.aMagnetico($0 + s.correccion, 0), "Bien corregido, desde tu derrota.") }
        case .tiempo:
            guard let gs = x[.gs] ?? Optional(s.gs), gs > 0 else { return nil }
            return ((x[.distancia] ?? s.nm) / gs * 60, "Bien calculado, con tu distancia y tu GS.")
        case .litros: return x[.tiempo].map { ($0 / 60 * e.consumoLph, "Bien calculado, con tu tiempo.") }
        default: return nil
        }
    }

    /// Si el número es justo el que da un error conocido, cuál. Sin una sola explicación clara, nil.
    private static func porQue(_ c: Campo, _ v: Double, _ t: Tramo, _ e: Ejercicio, _ s: Solucion) -> String? {
        let w = t.variacionW, alReves = Viento(direccion: e.viento.direccion + 180, velocidad: e.viento.velocidad)
        let candidatos: [(Double, String)] = switch c {
        case .distancia: [(s.nm * 1.852, "Parecen kilómetros: son millas náuticas."), (s.nm * 1.15078, "Parecen millas terrestres.")]
        case .derrota: [
            (s.derrotaT, "Es la derrota verdadera: falta aplicarle la variación."),
            (Nav.aMagnetico(s.derrotaT, -w), "La variación va para el otro lado: \(w >= 0 ? "oeste se suma" : "este se resta")."),
            (s.derrotaM + 180, "Es la recíproca: la mediste para volver."),
        ]
        case .rumbo: [
            (s.derrotaM, "Es la derrota: falta corregir por el viento."),
            (s.derrotaM - s.correccion, "Corregiste para el otro lado: la nariz va hacia el viento."),
            (s.derrotaT + s.correccion, "Es el rumbo verdadero: falta la variación."),
            (s.rumboM + 180, "Es el recíproco."),
        ]
        case .gs: [
            (e.tasKt, "Es la TAS: falta el viento."),
            (alReves.gs(tas: e.tasKt, derrotaT: s.derrotaT) ?? -99, "El viento está al revés: \(Int(e.viento.direccion))° es de dónde viene."),
        ]
        case .tiempo: [(s.nm / e.tasKt * 60, "Lo calculaste con la TAS, no con la GS."), (s.minutos / 60, "Está en horas: va en minutos.")]
        case .litros: [(s.nm / e.tasKt * e.consumoLph, "Lo calculaste con la TAS, no con la GS."), (e.consumoLph, "Es lo que gasta en una hora, no en el tramo.")]
        }
        // Un candidato pegado al valor correcto no explica nada.
        return candidatos.first { x in cerca(c, v, x.0) && !cerca(c, x.0, s.valor(c)) }?.1
    }

    /// Cómo se llega, paso a paso.
    static func pasos(_ t: Tramo, _ e: Ejercicio) -> [String] {
        guard let s = resolver(t, e) else { return [] }
        func g(_ x: Double) -> String { String(format: "%03d°", (Int(x.rounded()) % 360 + 360) % 360) }
        func n(_ x: Double, _ d: Int = 0) -> String { String(format: "%.\(d)f", x).replacingOccurrences(of: ".", with: ",") }
        let v = abs(Int(t.variacionW.rounded())), c = Int(s.correccion.rounded())
        return [
            "En la carta: \(n(s.nm, 1)) NM con derrota verdadera \(g(s.derrotaT)).",
            "Variación \(v)° \(t.variacionW >= 0 ? "oeste, se suma" : "este, se resta"): derrota magnética \(g(s.derrotaM)).",
            "Con el viento de \(g(e.viento.direccion))/\(n(e.viento.velocidad)) (verdadero, igual que la derrota): " + (c == 0 ? "casi no hay deriva, el rumbo queda en \(g(s.rumboM))." : "\(abs(c))° a la \(c > 0 ? "derecha" : "izquierda"), rumbo magnético \(g(s.rumboM))."),
            "GS \(n(s.gs)) kt, \(s.gs >= e.tasKt ? "\(n(s.gs - e.tasKt)) más" : "\(n(e.tasKt - s.gs)) menos") que la TAS.",
            "\(n(s.nm, 1)) NM a \(n(s.gs)) kt: \(n(s.minutos)) min. A \(n(e.consumoLph)) L/h, \(n(s.litros, 1)) L.",
        ]
    }

    // MARK: inventar uno

    /// Una travesía de `cuantos` tramos entre aeródromos del país cerca de `cerca`, sin volver por donde vino. nil si no hay con qué.
    static func inventar(_ aerodromos: [DatosVuelo.Aerodromo], cerca: Punto, tramos cuantos: Int, tasKt: Double, consumoLph: Double,
                         variacion: (Punto) -> Double?, con azar: inout some RandomNumberGenerator) -> Ejercicio? {
        let todos = aerodromos.filter { $0.icao.hasPrefix("SA") && $0.icao.count == 4 }
            .map { PuntoRuta(codigo: $0.icao, nombre: $0.nombre, lat: $0.lat, lon: $0.lon) }
        guard tasKt > 0, var aca = todos.min(by: { Nav.distanciaNm($0.punto, cerca) < Nav.distanciaNm($1.punto, cerca) }) else { return nil }
        let viento = Viento(direccion: Double(Int.random(in: 1...36, using: &azar) * 10), velocidad: Double(Int.random(in: 8...max(9, min(25, Int(tasKt / 4))), using: &azar)))
        var usados = [aca.codigo], tramos: [Tramo] = [], antes: Double?
        for _ in 0..<cuantos {
            let sirven = todos.filter { p in
                let nm = Nav.distanciaNm(aca.punto, p.punto)
                guard !usados.contains(p.codigo), nm >= 15, nm <= 60 else { return false }
                return antes.map { abs(giro(Nav.rumboVerdadero(aca.punto, p.punto) - $0)) < 130 } ?? true
            }
            guard let p = sirven.randomElement(using: &azar), let w = variacion(aca.punto) else { break }
            tramos.append(.init(desde: aca, hasta: p, variacionW: w.rounded()))
            antes = Nav.rumboVerdadero(aca.punto, p.punto)
            usados.append(p.codigo)
            aca = p
        }
        return tramos.isEmpty ? nil : .init(tramos: tramos, tasKt: tasKt, consumoLph: consumoLph, viento: viento)
    }
}
