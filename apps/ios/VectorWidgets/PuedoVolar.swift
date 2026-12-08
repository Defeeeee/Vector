import SwiftUI
import WidgetKit

/// «¿Puedo volar hoy?» y las horas, en el inicio y en la pantalla bloqueada. Lee la foto que dejó
/// la app (`Instantanea`); no pide nada a la red.
struct PuedoVolar: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PuedoVolar", provider: Proveedor()) { e in
            VistaPuedoVolar(e: e)
                .containerBackground(for: .widget) { Color(red: 0x0B / 255, green: 0x0D / 255, blue: 0x10 / 255) }
        }
        .configurationDisplayName("¿Puedo volar hoy?")
        .description("Tu estado según la RAAC y tus horas, de lo último que leyó Vector.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private let cian = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)

private func color(_ tono: String) -> Color {
    switch tono {
    case "ok": return Color(red: 0.20, green: 0.83, blue: 0.60)
    case "aviso": return Color(red: 0.98, green: 0.75, blue: 0.14)
    case "mal": return Color(red: 0.97, green: 0.44, blue: 0.44)
    default: return .secondary
    }
}

private func icono(_ tono: String) -> String {
    switch tono {
    case "ok": return "checkmark.seal.fill"
    case "aviso": return "exclamationmark.triangle.fill"
    case "mal": return "xmark.octagon.fill"
    default: return "questionmark.circle"
    }
}

struct VistaPuedoVolar: View {
    @Environment(\.widgetFamily) private var familia
    let e: Entrada

    /// Sin foto o con una vieja, no se afirma nada.
    private var tono: String { guard let f = e.foto, !f.vieja else { return "neutro" }; return f.tono }
    private var frase: String {
        guard let f = e.foto else { return "Abrí Vector para ver si podés volar." }
        if f.vieja { return "Abrí Vector para actualizar." }
        return f.puede ?? "Sin datos para decirlo."
    }

    var body: some View {
        switch familia {
        case .accessoryInline:
            Label(e.foto.flatMap { $0.vieja ? nil : $0.puede } ?? "Vector", systemImage: icono(tono))
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "airplane").font(.caption2)
                Text(e.foto?.horasTotales.map { Instantanea.horas($0) } ?? "–").font(.system(.body, design: .rounded).weight(.bold)).minimumScaleFactor(0.5)
                Text("h").font(.caption2)
            }
            .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("¿Puedo volar?", systemImage: icono(tono)).font(.caption.weight(.semibold)).widgetAccentable()
                Text(frase).font(.caption2).lineLimit(2)
                if let h = e.foto?.horasTotales { Text("\(Instantanea.horas(h)) h").font(.caption2.monospacedDigit()) }
            }
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                estado
                Divider().overlay(Color.white.opacity(0.15))
                horas
            }
            .foregroundStyle(.white)
        default:
            estado.foregroundStyle(.white)
        }
    }

    private var estado: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("¿PUEDO VOLAR HOY?").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(cian).kerning(0.8)
            Image(systemName: icono(tono)).font(.title2).foregroundStyle(color(tono))
            Text(frase).font(.system(size: 13, weight: .semibold)).lineLimit(4).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let f = e.foto {
                Text(.currentDate, format: .reference(to: f.leidaEn, allowedFields: [.day, .hour, .minute], maxFieldCount: 1)).font(.system(size: 9)).foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var horas: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HORAS").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(cian).kerning(0.8)
            Text(e.foto?.horasTotales.map { Instantanea.horas($0) } ?? "–").font(.system(size: 30, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
            if let u = e.foto?.ultimos30 { Text("\(Instantanea.horas(u)) h en 30 días").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)) }
            if let q = e.foto?.queda { Text(q).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(2) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
