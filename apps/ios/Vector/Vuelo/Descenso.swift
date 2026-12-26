import Foundation

/// Cuándo empezar a bajar (0.15), para llegar a la altura del circuito `antesNm` antes del aeródromo. Con la
/// altura del GPS, la GS de ahora y el régimen que elige el piloto. Puro.
enum Descenso {
    static let fpmDeEntrada = 500.0
    static let antesNm = 3.0
    /// Con menos que esto por bajar, no hay nada que avisar.
    static let minimoFt = 300.0

    struct Guia: Equatable {
        var objetivoFt: Double
        /// Hasta donde hay que empezar; negativo si ya se pasó.
        var faltaNm: Double
        var faltaMin: Double
        /// Lo que hace falta desde ahora para llegar a esa altura.
        var fpmNecesario: Double
    }

    static func calcular(altitudFt: Double?, objetivoFt: Double?, alDestinoNm: Double?, gsKt: Double?, fpm: Double) -> Guia? {
        guard let alt = altitudFt, let obj = objetivoFt, let nm = alDestinoNm, let gs = gsKt, gs > 40, fpm > 0, alt - obj > minimoFt, nm > antesNm else { return nil }
        let bajando = (alt - obj) / fpm * gs / 60, falta = nm - antesNm - bajando
        return Guia(objetivoFt: obj, faltaNm: falta, faltaMin: falta / gs * 60, fpmNecesario: (alt - obj) / ((nm - antesNm) / gs * 60))
    }

    /// La banda: desde 5 minutos antes.
    static func texto(_ g: Guia, en aerodromo: String, vario: Double?) -> String? {
        let a = "\(EnVuelo.miles(g.objetivoFt)) ft"
        let hace = "\(EnVuelo.miles((g.fpmNecesario / 50).rounded(.up) * 50)) ft/min"
        if let v = vario, v < -200, g.faltaMin < 1 {
            return "Bajando a \(EnVuelo.miles((-v / 50).rounded() * 50)) ft/min. Para llegar a \(a) en \(aerodromo) hacen falta \(hace)."
        }
        if g.faltaMin > 5 { return nil }
        if g.faltaMin >= 0.5 { return "Empezá a bajar en \(Ruta.duracionCorta(g.faltaMin)) (\(Aviso.nmCorto(g.faltaNm)) NM), a \(a) para \(aerodromo)." }
        return "Empezá a bajar: \(hace) hasta \(a) para \(aerodromo)."
    }
}
