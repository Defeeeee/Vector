import SwiftUI
import WidgetKit

/// Lo que te queda con la escuela: las horas del pack (y hasta cuándo alcanzan a tu ritmo) o el saldo.
/// Todo lo escribe el server (`queda` del inicio); el widget sólo lo dibuja.
struct LoQueTeQueda: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LoQueTeQueda", provider: Proveedor()) { e in
            VistaQueda(foto: e.foto)
                .containerBackground(for: .widget) { W.noche }
                .widgetURL(URL(string: "vector://inicio"))
        }
        .configurationDisplayName("Lo que te queda")
        .description("Las horas de tu pack o tu saldo con la escuela, y hasta cuándo te alcanzan.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct VistaQueda: View {
    @Environment(\.widgetFamily) private var familia
    let foto: Instantanea?

    var body: some View {
        if foto == nil {
            if familia.esAccesorio { Text("Abrí Vector") } else { SinFoto() }
        } else if let p = foto?.pack {
            if p.esSaldo { saldo(p) } else { horas(p) }
        } else {
            if familia.esAccesorio { Text("Sin pack ni saldo") } else { SinFoto(texto: "Cargá tu pack de horas o tu saldo en el Hangar para verlo acá.") }
        }
    }

    @ViewBuilder
    private func horas(_ p: FotoPack) -> some View {
        let restan = p.restan ?? 0
        let total = max(p.total ?? 0, restan)
        let fraccion = total > 0 ? restan / total : 0
        let color = (p.poco ?? false) || restan <= 0 ? W.aviso : W.cian
        switch familia {
        case .accessoryInline:
            Text("Pack: \(Instantanea.horas(restan)) h")
        case .accessoryCircular:
            Gauge(value: fraccion) { Text("h") } currentValueLabel: { Text(Instantanea.horas(restan)).minimumScaleFactor(0.5) }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Te quedan \(Instantanea.horas(restan)) h").font(.caption.weight(.semibold)).widgetAccentable()
                if let a = p.alcanza { Text("A tu ritmo, hasta el \(a)").font(.caption2) }
                Gauge(value: fraccion) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Rotulo(texto: p.detalle ?? "Tu pack")
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Instantanea.horas(restan)).font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(color)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text("h").font(.system(size: 13, weight: .semibold)).foregroundStyle(W.tenue)
                }
                .padding(.top, 2)
                if total > 0 { Text("de \(Instantanea.horas(total)) h").font(.system(size: 10)).foregroundStyle(W.tenue) }
                Barra(fraccion: fraccion, color: color)
                Spacer(minLength: 0)
                if let a = p.alcanza {
                    Text("A tu ritmo, hasta el \(a)").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                }
                if let f = foto { PieFoto(foto: f) }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func saldo(_ p: FotoPack) -> some View {
        let texto = p.saldoTexto ?? "–"
        let negativo = texto.hasPrefix("−") || texto.hasPrefix("-")
        switch familia {
        case .accessoryInline:
            Text("Saldo: \(texto)")
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "creditcard").font(.caption2)
                Text(texto).font(.system(.caption, design: .rounded).weight(.bold)).minimumScaleFactor(0.4).lineLimit(1)
            }
            .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Saldo \(texto)").font(.caption.weight(.semibold)).widgetAccentable()
                if let h = p.alcanzaHoras { Text("Te alcanza para \(h) h").font(.caption2) }
                if let m = p.mes { Text("Este mes: \(m)").font(.caption2).lineLimit(1) }
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Rotulo(texto: "Tu saldo")
                Text(texto).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(negativo ? W.mal : .white)
                    .minimumScaleFactor(0.5).lineLimit(1).padding(.top, 2)
                if let h = p.alcanzaHoras { Text("Te alcanza para \(h) h").font(.system(size: 11, weight: .medium)) }
                Spacer(minLength: 0)
                if let m = p.mes { Text("Este mes: \(m)").font(.system(size: 9)).foregroundStyle(W.tenue).lineLimit(2) }
                if let f = foto { PieFoto(foto: f) }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
