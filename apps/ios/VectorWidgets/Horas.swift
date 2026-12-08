import SwiftUI
import WidgetKit

/// Tus horas: el total del libro en grande y lo que volaste en los últimos 30 días. Los dos números son los del
/// inicio (`carrera`), con la misma regla: los simuladores no cuentan como vuelo y la apertura suma al total.
struct TusHoras: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TusHoras", provider: Proveedor()) { e in
            VistaHoras(foto: e.foto)
                .containerBackground(for: .widget) { W.noche }
                .widgetURL(URL(string: "vector://resumen"))
        }
        .configurationDisplayName("Tus horas")
        .description("Tus horas totales y las que volaste en los últimos 30 días.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct VistaHoras: View {
    @Environment(\.widgetFamily) private var familia
    let foto: Instantanea?

    var body: some View {
        if let foto, let total = foto.horasTotales {
            let mes = foto.ultimos30 ?? 0
            switch familia {
            case .accessoryInline:
                Text("\(Instantanea.horas(total)) h · \(Instantanea.horas(mes)) en 30 días")
            case .accessoryCircular:
                VStack(spacing: 0) {
                    Text(Instantanea.horas(total)).font(.system(.title3, design: .rounded).weight(.bold))
                        .minimumScaleFactor(0.4).lineLimit(1)
                    Text("+\(Instantanea.horas(mes))").font(.system(size: 10, weight: .semibold).monospacedDigit())
                    Text("30 d").font(.system(size: 8))
                }
                .widgetAccentable()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("Tus horas").font(.caption.weight(.semibold)).widgetAccentable()
                    Text("\(Instantanea.horas(total)) h").font(.system(.title3, design: .rounded).weight(.bold))
                    Text("\(Instantanea.horas(mes)) h en 30 días").font(.caption2.monospacedDigit())
                }
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Rotulo(texto: "Tus horas")
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Instantanea.horas(total)).font(.system(size: 34, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.5).lineLimit(1)
                        Text("h").font(.system(size: 13, weight: .semibold)).foregroundStyle(W.tenue)
                    }
                    .padding(.top, 2)
                    if let v = foto.vuelos {
                        Text("\(v) vuelos").font(.system(size: 10)).foregroundStyle(W.tenue)
                    }
                    Spacer(minLength: 0)
                    Text("Últimos 30 días").font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(W.tenue)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Instantanea.horas(mes)).font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(mes > 0 ? W.cian : W.tenue)
                        Text("h").font(.system(size: 11, weight: .semibold)).foregroundStyle(W.tenue)
                    }
                    PieFoto(foto: foto)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if foto != nil {
            if familia.esAccesorio { Text("Sin horas") } else { SinFoto(texto: "No se pudieron leer tus horas. Abrí Vector para actualizar.") }
        } else {
            if familia.esAccesorio { Text("Abrí Vector") } else { SinFoto() }
        }
    }
}
