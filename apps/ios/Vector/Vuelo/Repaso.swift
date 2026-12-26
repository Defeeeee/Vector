import Foundation

/// Lo planificado al salir, guardado con el track.
struct PlanVolado: Codable, Equatable {
    var puntos: [PuntoRuta]
    /// Los de cada tramo; nil si no se sabía (sin avión).
    var minutos: [Double?]
    var altitudFt: Double
    var litros: Double?
    var vientos: [Viento?]?
}

/// El vuelo contra lo planificado (0.15). Puro.
enum Repaso {
    static let cercaNm = 3.0

    static func dia(_ ms: Double) -> String {
        let p = Track.fechaArgentina(ms).split(separator: "-")
        return p.count == 3 ? "\(p[2])/\(p[1])/\(p[0])" : ""
    }

    struct Tramo: Equatable { var desde: String; var hasta: String; var nm: Double; var planMin: Double?; var realMin: Double? }

    /// Cuándo pasó por cada punto (ms): el más cercano de la primera vez que estuvo a menos de 3 NM. La salida es
    /// el despegue y la llegada, el aterrizaje. nil = no pasó cerca.
    static func pasos(_ puntos: [PuntoTrack], _ ruta: [Punto]) -> [Double?] {
        guard !puntos.isEmpty, ruta.count > 1 else { return ruta.map { _ in nil } }
        let m = Track.movimientos(puntos)
        func nm(_ i: Int, _ q: Punto) -> Double { Track.distanciaNm(puntos[i].lat, puntos[i].lon, q.lat, q.lon) }
        var desde = m.despegues.first.flatMap { t in puntos.firstIndex { $0.t >= t } } ?? 0
        var out: [Double?] = [nm(desde, ruta[0]) <= cercaNm ? puntos[desde].t : nil]
        for (k, q) in ruta.enumerated().dropFirst() {
            var mejor: (i: Int, d: Double)?
            for i in desde..<puntos.count {
                let d = nm(i, q)
                if d <= cercaNm { if mejor == nil || d < mejor!.d { mejor = (i, d) } } else if mejor != nil { break }
            }
            guard let b = mejor else { out.append(nil); continue }
            desde = b.i
            let toque = k == ruta.count - 1 ? m.aterrizajes.first { t in t >= puntos[b.i].t - 600_000 && puntos.contains { abs($0.t - t) < 1 && Track.distanciaNm($0.lat, $0.lon, q.lat, q.lon) <= cercaNm } } : nil
            out.append(toque ?? puntos[b.i].t)
        }
        return out
    }

    static func tramos(_ puntos: [PuntoTrack], _ plan: PlanVolado) -> [Tramo] {
        let t = pasos(puntos, plan.puntos.map(\.punto))
        return (1..<max(1, plan.puntos.count)).map { i in
            let a = plan.puntos[i - 1], b = plan.puntos[i]
            return Tramo(desde: a.codigo, hasta: b.codigo, nm: Nav.distanciaNm(a.punto, b.punto), planMin: plan.minutos.indices.contains(i - 1) ? plan.minutos[i - 1] : nil,
                         realMin: t[i - 1].flatMap { x in t[i].map { ($0 - x) / 60_000 } }.flatMap { $0 > 0 ? $0 : nil })
        }
    }

    struct Desvio: Equatable { var nm: Double; var t: Double }

    /// Lo más que se apartó de la línea planificada, sin contar 3 NM alrededor de la salida y la llegada.
    static func desvioMaximo(_ puntos: [PuntoTrack], _ ruta: [Punto]) -> Desvio? {
        guard ruta.count > 1 else { return nil }
        var peor: Desvio?
        for p in puntos where (p.gsKt ?? 0) > Track.aireKt {
            let q = Punto(lat: p.lat, lon: p.lon)
            if min(Nav.distanciaNm(q, ruta[0]), Nav.distanciaNm(q, ruta[ruta.count - 1])) < cercaNm { continue }
            let d = zip(ruta, ruta.dropFirst()).map { Nav.aSegmento(q, $0, $1).d }.min()!
            if peor == nil || d > peor!.nm { peor = Desvio(nm: d, t: p.t) }
        }
        return peor
    }

    /// En el aire, según la velocidad del GPS: del primer despegue al último aterrizaje.
    static func enElAireMin(_ puntos: [PuntoTrack]) -> Double? {
        let m = Track.movimientos(puntos)
        guard let a = m.despegues.first, let b = m.aterrizajes.last, b > a else { return nil }
        return (b - a) / 60_000
    }

    /// La altitud que más se mantuvo: la mediana en el aire.
    static func crucero(_ puntos: [PuntoTrack]) -> Double? {
        let a = puntos.filter { ($0.gsKt ?? 0) > Track.aireKt }.compactMap(\.altFt).sorted()
        return a.count > 5 ? a[a.count / 2] : nil
    }

    /// De a poco para el gráfico y el mapa, sin perder la primera ni la última.
    static func ralear(_ p: [PuntoTrack], _ maximo: Int) -> [PuntoTrack] {
        guard p.count > maximo, maximo > 2 else { return p }
        let paso = Double(p.count - 1) / Double(maximo - 1)
        return (0..<maximo).map { p[Int((Double($0) * paso).rounded())] }
    }
}
