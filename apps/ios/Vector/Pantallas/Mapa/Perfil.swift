import Charts
import SwiftUI

/// El corte vertical: el terreno, los espacios que cruza la ruta y a qué altitud vas.
struct PerfilVertical: View {
    let corte: CorteDeRuta
    let altitudFt: Double
    let avion: Lectura?
    let ruta: [PuntoRuta]

    private var techo: Double {
        let t = corte.terrenoMaximo?.terrenoFt ?? 0
        return max(altitudFt, avion?.altitudFt ?? 0, t) * 1.25 + 1500
    }

    /// Por dónde va el avión: el tramo más cercano, más lo que hizo de él.
    private var avance: Double? {
        guard let a = avion else { return nil }
        let p = Punto(lat: a.lat, lon: a.lon), q = ruta.map(\.punto)
        guard let (i, nm) = RutaEditable.tramoCercano(q, p), nm < 10, corte.puntos.count == q.count else { return nil }
        return min(corte.puntos[i + 1].nm, corte.puntos[i].nm + Nav.distanciaNm(q[i], p))
    }

    private func color(_ tipo: String) -> Color { switch tipo { case "TMA": .blue; case "CTR": .pink; default: .purple } }

    /// Los que a la altitud elegida se cruzan (o no se sabe).
    private var cruza: [CorteDeRuta.Tramo] {
        corte.espacios.filter { t in
            guard let piso = t.espacio.pisoFt, let techo = t.espacio.techoFt else { return true }
            return t.espacio.pisoAgl || (altitudFt >= piso && altitudFt <= techo)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Chart {
                ForEach(corte.espacios) { t in
                    RectangleMark(xStart: .value("Desde", t.desdeNm), xEnd: .value("Hasta", t.hastaNm),
                                  yStart: .value("Piso", min(techo, t.espacio.pisoAgl ? 0 : t.espacio.pisoFt ?? 0)), yEnd: .value("Techo", min(techo, t.espacio.techoFt ?? techo)))
                        .foregroundStyle(color(t.espacio.tipo).opacity(0.22))
                }
                ForEach(Array(corte.muestras.enumerated()), id: \.offset) { _, m in
                    if let h = m.terrenoFt {
                        AreaMark(x: .value("NM", m.nm), yStart: .value("Base", 0), yEnd: .value("Terreno", h), series: .value("Serie", "terreno"))
                            .foregroundStyle(h > altitudFt - 500 ? Tema.mal : h > altitudFt - 1000 ? Tema.aviso : Color(red: 0.42, green: 0.36, blue: 0.28))
                    }
                }
                RuleMark(y: .value("Altitud", altitudFt)).foregroundStyle(Tema.magenta).lineStyle(.init(lineWidth: 3))
                ForEach(Array(corte.puntos.enumerated()), id: \.offset) { _, p in
                    RuleMark(x: .value("Punto", p.nm)).foregroundStyle(.white.opacity(0.25)).lineStyle(.init(lineWidth: 0.5))
                }
                if let x = avance, let y = avion?.altitudFt {
                    PointMark(x: .value("Avión", x), y: .value("Alt", min(techo, y))).foregroundStyle(.white).symbolSize(110)
                }
            }
            .chartXScale(domain: 0...max(1, corte.totalNm))
            .chartYScale(domain: 0...techo)
            .chartXAxis {
                AxisMarks(values: corte.puntos.map(\.nm)) { v in
                    AxisValueLabel(anchor: v.index == 0 ? .topLeading : v.index == corte.puntos.count - 1 ? .topTrailing : .top, collisionResolution: .greedy) { Text(corte.puntos[v.index].nombre).font(Tema.mono(10, .semibold)) }
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisValueLabel { Text(Formato.entero(Int(v.as(Double.self) ?? 0))).font(Tema.mono(10)) }
            } }
            .frame(height: 190)
            .accessibilityLabel("Perfil de la ruta: terreno y espacios aéreos")

            if corte.terrenoCompleto, let m = corte.terrenoMaximo, let h = m.terrenoFt {
                Text("Lo más alto a 2 NM de la ruta: \(Formato.entero(Int((h / 10).rounded(.up)) * 10)) ft, a \(Int(m.nm.rounded())) NM de la salida.")
                    .font(.subheadline).foregroundStyle(h > altitudFt - 500 ? Tema.mal : h > altitudFt - 1000 ? Tema.aviso : .primary)
            } else {
                Text("Falta el terreno de una parte de la ruta: ahí no se sabe la altura.").font(.subheadline).foregroundStyle(Tema.aviso)
            }
            ForEach(cruza) { t in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(color(t.espacio.tipo)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.espacio.nombre).font(.subheadline.weight(.semibold))
                        Text("\(t.espacio.limites) · del NM \(Int(t.desdeNm.rounded())) al \(Int(t.hastaNm.rounded()))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let d = t.espacio.dependencia { Text(d.mhz.first ?? d.distintivo).font(Tema.mono(13, .semibold)) }
                }
            }
            Text("Terreno: Terrain Tiles (SRTM y otras), orientativo y sin obstáculos.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}
