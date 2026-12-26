import SwiftUI

/// Los datos que el piloto puede poner en cada casillero. Tocar uno lo cambia.
enum Instrumento: String, CaseIterable, Identifiable {
    case gs, alt, trk, vs, dtk, xtk, dist, ete, eta, distFin, eteFin, etaFin, bajar, tiempo, tramo, tanque, utc, precision
    var id: String { rawValue }

    static let deEntrada: [Instrumento] = [.gs, .alt, .trk, .vs, .xtk, .distFin, .eteFin, .etaFin]

    var rotulo: String {
        switch self {
        case .gs: "GS"
        case .alt: "ALT GPS"
        case .trk: "TRK"
        case .vs: "VARIO"
        case .dtk: "DTK"
        case .xtk: "DESVÍO"
        case .dist: "AL PRÓX."
        case .ete: "ETE PRÓX."
        case .eta: "ETA PRÓX."
        case .distFin: "AL DESTINO"
        case .eteFin: "ETE DEST."
        case .etaFin: "ETA DEST."
        case .bajar: "BAJAR EN"
        case .tiempo: "VUELO"
        case .tramo: "TRAMO"
        case .tanque: "TANQUE"
        case .utc: "UTC"
        case .precision: "GPS ±"
        }
    }

    var nombre: String {
        switch self {
        case .gs: "Velocidad sobre el suelo"
        case .alt: "Altitud del GPS"
        case .trk: "Derrota que estás volando"
        case .vs: "Ascenso o descenso"
        case .dtk: "Derrota del tramo"
        case .xtk: "Desvío lateral del tramo"
        case .dist: "Distancia al próximo punto"
        case .ete: "Tiempo al próximo punto"
        case .eta: "Hora en el próximo punto"
        case .distFin: "Distancia al destino"
        case .eteFin: "Tiempo al destino"
        case .etaFin: "Hora de llegada al destino"
        case .bajar: "Cuándo empezar a bajar"
        case .tiempo: "Tiempo grabando"
        case .tramo: "Cronómetro del tramo"
        case .tanque: "Cronómetro del tanque"
        case .utc: "Hora UTC"
        case .precision: "Error del GPS"
        }
    }

    @MainActor
    func valor(_ g: Grabador, _ ahora: Date) -> (String, String?) {
        let nada = ("—", String?.none)
        guard let l = g.ultima else {
            switch self {
            case .utc: return (Hora.utc(ahora), "Z")
            case .tiempo: return (Reloj.texto(ahora.timeIntervalSince1970 - (g.track?.inicio ?? ahora.timeIntervalSince1970 * 1000) / 1000), nil)
            default: return nada
            }
        }
        let p = Punto(lat: l.lat, lon: l.lon)
        let v = DatosParaVolar.shared.catalogo.variacionW(cerca: p)
        func rumbo(_ t: Double) -> (String, String?) { (String(format: "%03d", Int((v.map { Nav.aMagnetico(t, $0) } ?? t).rounded()) % 360), v == nil ? "°V" : "°M") }
        func nm(_ x: Double) -> (String, String?) { (x < 100 ? Aviso.nmCorto(x) : "\(Int(x.rounded()))", "NM") }
        let proximo = g.puntoProximo.map { Ruta.hacia(p, $0.punto, l.gsKt) }
        let fin: (nm: Double, min: Double?)? = proximo.map { h in
            let resto = g.ruta.count > g.proximo + 1 ? (g.proximo + 1..<g.ruta.count).reduce(0.0) { $0 + Nav.distanciaNm(g.ruta[$1 - 1].punto, g.ruta[$1].punto) } : 0
            let d = h.distanciaNm + resto
            return (d, (l.gsKt ?? 0) > 20 ? d / l.gsKt! * 60 : nil)
        }
        func reloj(_ m: Double?) -> (String, String?) { m.map { (ResumenDeRuta.reloj($0), nil) } ?? nada }
        func hora(_ m: Double?) -> (String, String?) { m.map { (Hora.argentina(ahora.addingTimeInterval($0 * 60)), nil) } ?? nada }
        switch self {
        case .gs: return l.gsKt.map { ("\(Int($0.rounded()))", "kt") } ?? nada
        case .alt: return l.altitudFt.map { (Formato.entero(Int(($0 / 10).rounded()) * 10), "ft") } ?? nada
        case .trk: return l.rumbo.map(rumbo) ?? nada
        case .vs: return Navegar.vario(g.track?.puntos ?? [], ahora).map { (String(format: "%@%d", $0 > 0 ? "+" : $0 < 0 ? "−" : "", abs(Int(($0 / 50).rounded()) * 50)), "fpm") } ?? nada
        case .dtk: return g.ruta.indices.contains(g.proximo) && g.proximo > 0 ? rumbo(Nav.rumboVerdadero(g.ruta[g.proximo - 1].punto, g.ruta[g.proximo].punto)) : nada
        case .xtk:
            guard g.proximo > 0, g.ruta.indices.contains(g.proximo) else { return nada }
            let x = Navegar.desvio(p, g.ruta[g.proximo - 1].punto, g.ruta[g.proximo].punto)
            return (Aviso.nmCorto(abs(x)), abs(x) < 0.05 ? "NM" : x > 0 ? "der" : "izq")
        case .dist: return proximo.map { nm($0.distanciaNm) } ?? nada
        case .ete: return reloj(proximo?.eteMin)
        case .eta: return hora(proximo?.eteMin)
        case .distFin: return fin.map { nm($0.nm) } ?? nada
        case .eteFin: return reloj(fin?.min)
        case .etaFin: return hora(fin?.min)
        case .bajar: return g.descenso.map { $0.faltaMin < 0.5 ? ("Ya", "\(EnVuelo.miles(($0.fpmNecesario / 50).rounded(.up) * 50)) fpm") : (ResumenDeRuta.reloj($0.faltaMin), nil) } ?? nada
        case .tiempo: return g.track.map { (Reloj.texto(ahora.timeIntervalSince1970 - $0.inicio / 1000), nil) } ?? nada
        case .tramo: return g.tramoDesde.map { (Reloj.texto(ahora.timeIntervalSince($0)), nil) } ?? nada
        case .tanque: return g.tanqueDesde.map { (Reloj.texto(ahora.timeIntervalSince($0)), nil) } ?? nada
        case .utc: return (Hora.utc(ahora), "Z")
        case .precision: return l.precisionM.isFinite ? ("\(Int(l.precisionM.rounded()))", "m") : nada
        }
    }
}

enum Navegar {
    /// Desvío lateral en NM respecto de la línea `a → b`: positivo a la derecha.
    static func desvio(_ p: Punto, _ a: Punto, _ b: Punto) -> Double {
        let k = cos(p.lat * .pi / 180) * 60
        let bx = (b.lon - a.lon) * k, by = (b.lat - a.lat) * 60, px = (p.lon - a.lon) * k, py = (p.lat - a.lat) * 60
        let l = hypot(bx, by)
        return l > 0 ? (px * by - py * bx) / l : hypot(px, py)
    }

    /// Pies por minuto en los últimos 20 s del track; nil si no hay con qué o el dato es viejo.
    static func vario(_ puntos: [PuntoTrack], _ ahora: Date) -> Double? {
        let ms = ahora.timeIntervalSince1970 * 1000
        guard let u = puntos.last, let alto = u.altFt, ms - u.t < 15_000,
              let a = puntos.reversed().first(where: { u.t - $0.t >= 12_000 && $0.altFt != nil }), u.t - a.t < 40_000 else { return nil }
        return (alto - a.altFt!) / ((u.t - a.t) / 60_000)
    }
}

/// Los casilleros. Tocar uno abre la lista para elegir qué muestra; queda guardado.
struct Instrumentos: View {
    let cuantos: Int
    let columnas: Int
    @EnvironmentObject var grabador: Grabador
    @AppStorage("vector.instrumentos") private var guardados = ""

    private var elegidos: [Instrumento] {
        let g = guardados.split(separator: ",").compactMap { Instrumento(rawValue: String($0)) }
        return Array((g + Instrumento.deEntrada.dropFirst(g.count)).prefix(cuantos))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columnas), spacing: 0) {
                ForEach(Array(elegidos.enumerated()), id: \.offset) { i, q in
                    let v = q.valor(grabador, ctx.date)
                    Menu {
                        Picker("Mostrar", selection: Binding(get: { q }, set: { poner($0, en: i) })) {
                            ForEach(Instrumento.allCases) { Text($0.nombre).tag($0) }
                        }
                    } label: {
                        VStack(spacing: 1) {
                            Text(q.rotulo).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(v.0).font(Tema.numero(columnas > 2 ? 23 : 30)).lineLimit(1).minimumScaleFactor(0.55)
                                if let u = v.1 { Text(u).font(.caption2).foregroundStyle(.secondary) }
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: columnas > 2 ? 50 : 62)
                        .overlay(alignment: .leading) { if i % columnas > 0 { Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.5) } }
                        .overlay(alignment: .top) { if i >= columnas { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) } }
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(q.nombre): \(v.0) \(v.1 ?? "")")
                }
            }
        }
    }

    private func poner(_ x: Instrumento, en i: Int) {
        // Se guardan los ocho: el panel del iPad y el teléfono comparten la elección.
        let g = guardados.split(separator: ",").compactMap { Instrumento(rawValue: String($0)) }
        var todos = Array((g + Instrumento.deEntrada.dropFirst(g.count)).prefix(8))
        guard todos.indices.contains(i) else { return }
        todos[i] = x
        guardados = todos.map(\.rawValue).joined(separator: ",")
    }
}
