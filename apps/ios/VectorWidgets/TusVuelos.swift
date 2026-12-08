import SwiftUI
import WidgetKit

/// Tus últimos vuelos y tus horas, con «Registrar» y «Volar» a un toque en los tamaños grandes.
struct TusVuelos: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TusVuelos", provider: Proveedor()) { e in
            VistaTusVuelos(foto: e.foto)
                .containerBackground(for: .widget) { W.noche }
                .widgetURL(URL(string: "vector://bitacora"))
        }
        .configurationDisplayName("Tus vuelos")
        .description("Tu último vuelo, tus horas de los últimos 30 días y accesos para registrar y volar.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

struct VistaTusVuelos: View {
    @Environment(\.widgetFamily) private var familia
    let foto: Instantanea?

    private var vuelos: [FotoVuelo] { foto?.vuelosRecientes ?? [] }

    var body: some View {
        if let foto {
            switch familia {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text("Último vuelo").font(.caption.weight(.semibold)).widgetAccentable()
                    if let v = vuelos.first {
                        Text("\(v.fecha) · \(v.ruta)").font(.caption2).lineLimit(1)
                        Text("\(v.horas) h · \(v.matricula)").font(.caption2.monospacedDigit()).lineLimit(1)
                    } else {
                        Text("Todavía no registraste vuelos").font(.caption2)
                    }
                }
            case .systemMedium:
                HStack(alignment: .top, spacing: 14) {
                    cifras(foto).frame(width: 104, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Rotulo(texto: "Últimos vuelos"); Spacer(); boton("Registrar", "plus", "registrar") }
                        ForEach(Array(vuelos.prefix(3))) { fila($0) }
                        if vuelos.isEmpty { Text("Todavía no registraste vuelos.").font(.system(size: 11)).foregroundStyle(W.tenue) }
                        Spacer(minLength: 0)
                    }
                }
                .foregroundStyle(.white)
            case .systemLarge:
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        cifras(foto)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 6) {
                            boton("Registrar", "plus", "registrar")
                            boton("Volar", "location.north.line.fill", "volar")
                        }
                    }
                    Divider().overlay(Color.white.opacity(0.12))
                    Rotulo(texto: "Últimos vuelos")
                    ForEach(Array(vuelos.prefix(5))) { fila($0) }
                    if vuelos.isEmpty { Text("Todavía no registraste vuelos.").font(.system(size: 12)).foregroundStyle(W.tenue) }
                    Spacer(minLength: 0)
                    PieFoto(foto: foto)
                }
                .foregroundStyle(.white)
            default:
                VStack(alignment: .leading, spacing: 3) {
                    Rotulo(texto: "Último vuelo")
                    if let v = vuelos.first {
                        Text(v.fecha).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(W.tenue).padding(.top, 3)
                        Text(v.ruta).font(.system(size: 15, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7)
                        Text("\(v.horas) h · \(v.matricula)").font(.system(size: 11).monospacedDigit()).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    } else {
                        Text("Todavía no registraste vuelos.").font(.system(size: 12)).foregroundStyle(W.tenue).padding(.top, 3)
                    }
                    Spacer(minLength: 0)
                    if let u = foto.ultimos30 {
                        Text("\(Instantanea.horas(u)) h en 30 días").font(.system(size: 10, weight: .medium)).foregroundStyle(W.cian)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            if familia.esAccesorio { Text("Abrí Vector") } else { SinFoto() }
        }
    }

    private func cifras(_ f: Instantanea) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Rotulo(texto: "Horas")
            Text(f.horasTotales.map { Instantanea.horas($0) } ?? "–").font(.system(size: 26, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5).lineLimit(1)
            if let u = f.ultimos30 { Text("\(Instantanea.horas(u)) h en 30 días").font(.system(size: 10)).foregroundStyle(.white.opacity(0.75)) }
            if let v = f.vuelos { Text("\(v) vuelos").font(.system(size: 10)).foregroundStyle(W.tenue) }
        }
    }

    private func fila(_ v: FotoVuelo) -> some View {
        HStack(spacing: 6) {
            Text(v.tipo).font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(v.tipo == "TRV" ? W.cian : v.tipo == "SIM" ? W.aviso : W.tenue)
                .frame(width: 22, alignment: .leading)
            Text(v.fecha).font(.system(size: 10, design: .monospaced)).foregroundStyle(W.tenue).frame(width: 44, alignment: .leading)
            Text(v.ruta).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Spacer(minLength: 4)
            Text(v.horas).font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
    }

    /// Un link a una pantalla de la app (`vector://…`); en los tamaños grandes cada uno abre lo suyo.
    private func boton(_ texto: String, _ icono: String, _ destino: String) -> some View {
        Link(destination: URL(string: "vector://\(destino)")!) {
            Label(texto, systemImage: icono)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(W.cian))
                .foregroundStyle(W.noche)
        }
    }
}
