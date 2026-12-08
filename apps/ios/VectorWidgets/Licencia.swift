import SwiftUI
import WidgetKit

/// El camino a la PPA (alumno) o la PCA: los requisitos de la RAAC 61 tal cual los cuenta el server
/// (`licencia` del inicio, 61.520(a) o 61.620). El widget no calcula nada.
struct CaminoLicencia: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CaminoLicencia", provider: Proveedor()) { e in
            VistaLicencia(foto: e.foto)
                .containerBackground(for: .widget) { W.noche }
                .widgetURL(URL(string: "vector://inicio"))
        }
        .configurationDisplayName("Camino a la licencia")
        .description("Cuánto te falta para la PPA o la PCA, requisito por requisito.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct VistaLicencia: View {
    @Environment(\.widgetFamily) private var familia
    let foto: Instantanea?

    private var l: FotoLicencia? { foto?.licencia }
    private var principal: FotoRequisito? { l?.principal }
    private var pendientes: Int { l?.requisitos.filter { !$0.completo }.count ?? 0 }

    /// "Te faltan 31,3 h", o lo que queda si las horas ya están.
    private var frase: String {
        guard let l else { return "" }
        if l.faltan > 0 { return "Faltan \(Instantanea.horas(l.faltan)) h" }
        if pendientes > 0 { return pendientes == 1 ? "Falta 1 requisito" : "Faltan \(pendientes) requisitos" }
        return "Requisitos cumplidos"
    }

    var body: some View {
        if let l, let p = principal {
            switch familia {
            case .accessoryInline:
                Text("\(l.meta): \(frase.lowercased())")
            case .accessoryCircular:
                Gauge(value: p.fraccion) {
                    Text(l.meta)
                } currentValueLabel: {
                    Text("\(Int((p.fraccion * 100).rounded()))").monospacedDigit()
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 3) {
                    Text("Camino a la \(l.meta)").font(.caption.weight(.semibold)).widgetAccentable()
                    Text(frase).font(.caption2)
                    Gauge(value: p.fraccion) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
                }
            case .systemMedium:
                HStack(spacing: 14) {
                    anillo(p).frame(width: 92, height: 92)
                    lista(l, max: 4)
                }
                .foregroundStyle(.white)
            case .systemLarge:
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        anillo(p).frame(width: 86, height: 86)
                        VStack(alignment: .leading, spacing: 4) {
                            Rotulo(texto: "Camino a la \(l.meta)")
                            Text(frase).font(.system(size: 20, weight: .bold))
                            Text("RAAC \(l.seccion)").font(.system(size: 10)).foregroundStyle(W.tenue)
                        }
                        Spacer(minLength: 0)
                    }
                    lista(l, max: 7, rotulo: false)
                }
                .foregroundStyle(.white)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Rotulo(texto: "Camino a la \(l.meta)")
                    anillo(p).frame(width: 78, height: 78).frame(maxWidth: .infinity)
                    Text(frase).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .foregroundStyle(.white)
            }
        } else if foto == nil {
            if familia.esAccesorio { Text("Abrí Vector") } else { SinFoto() }
        } else {
            if familia.esAccesorio { Text("Sin datos") } else { SinFoto(texto: "Cuando cargues vuelos, acá ves cuánto te falta para la licencia.") }
        }
    }

    private func anillo(_ p: FotoRequisito) -> some View {
        Anillo(fraccion: p.fraccion, color: p.completo ? W.ok : W.cian) {
            VStack(spacing: 0) {
                Text("\(Int((p.fraccion * 100).rounded()))%").font(.system(size: 20, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                Text("\(W.numero(p.actual)) / \(W.numero(p.objetivo, horas: false))").font(.system(size: 8).monospacedDigit())
                    .foregroundStyle(W.tenue).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 8)
        }
    }

    private func lista(_ l: FotoLicencia, max: Int, rotulo: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if rotulo {
                HStack {
                    Rotulo(texto: "Camino a la \(l.meta)")
                    Spacer()
                    Text(frase).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                }
            }
            // Primero lo que falta: lo cumplido ya no pide nada.
            ForEach(Array((l.requisitos.filter { !$0.completo } + l.requisitos.filter(\.completo)).prefix(max))) { r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(r.label).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 4)
                        if r.completo { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(W.ok) }
                        Text("\(W.numero(r.actual, horas: r.esHoras))/\(W.numero(r.objetivo, horas: false))")
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(W.tenue)
                    }
                    Barra(fraccion: r.fraccion, color: r.completo ? W.ok : W.cian)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

extension WidgetFamily {
    var esAccesorio: Bool { [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(self) }
}
