import Foundation

/// La planilla de navegación punto por punto. En tierra, con la GS planificada y el tiempo acumulado; en
/// vuelo, desde donde estás y con tu GS de ahora (la misma cuenta que los instrumentos de abajo). Puro.
enum NavLog {
    struct Fila: Equatable {
        enum Estado: Equatable { case salida, volado, activo, falta }
        var estado: Estado
        var nm: Double?
        var minutos: Double?
        /// Desde la salida o, en vuelo, desde ahora. nil si falta el tiempo de algún tramo de antes.
        var acumuladoMin: Double?
    }
    struct Vuelo { var proximo: Int; var alProximoNm: Double; var gsKt: Double? }

    /// Una fila por punto. `tramos[i]` va del punto `i` al `i + 1`.
    static func filas(_ tramos: [(nm: Double, minutos: Double?)], vuelo: Vuelo? = nil) -> [Fila] {
        guard let v = vuelo else {
            var acum: Double? = 0
            return [Fila(estado: .salida)] + tramos.map { t in
                acum = acum.flatMap { a in t.minutos.map { a + $0 } }
                return Fila(estado: .falta, nm: t.nm, minutos: t.minutos, acumuladoMin: acum)
            }
        }
        let gs = v.gsKt.flatMap { $0 > 20 ? $0 : nil }
        var acum: Double? = 0
        return (0...tramos.count).map { i in
            guard i >= v.proximo else { return Fila(estado: .volado) }
            let nm = i == v.proximo ? v.alProximoNm : tramos[i - 1].nm
            let min = gs.map { nm / $0 * 60 }
            acum = acum.flatMap { a in min.map { a + $0 } }
            return Fila(estado: i == v.proximo ? .activo : .falta, nm: nm, minutos: min, acumuladoMin: acum)
        }
    }

    /// Lo que falta: la suma de las filas que no se volaron. Sin el tiempo de una, el total no se da.
    static func total(_ f: [Fila]) -> (nm: Double, minutos: Double?) {
        let quedan = f.filter { $0.nm != nil }
        return (quedan.reduce(0) { $0 + $1.nm! }, quedan.isEmpty ? nil : quedan.last?.acumuladoMin)
    }

    /// Viento medio a lo largo de la ruta: positivo empuja, negativo frena.
    static func componente(nm: Double, minutos: Double, tasKt: Double) -> Double? {
        minutos > 0 && tasKt > 0 ? nm / (minutos / 60) - tasKt : nil
    }
}
