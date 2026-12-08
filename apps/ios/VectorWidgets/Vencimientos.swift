import SwiftUI
import WidgetKit

/// Lo que vence: el CMA, la licencia, las habilitaciones que cargaste en el Hangar, y la experiencia reciente.
/// Los días se cuentan hoy con la fecha de vencimiento (no cambia aunque la foto envejezca); el estado de la
/// experiencia reciente es el de la foto, y si la foto es vieja el pie lo dice.
struct Vencimientos: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Vencimientos", provider: Proveedor()) { e in
            VistaVencimientos(foto: e.foto, ahora: e.date)
                .containerBackground(for: .widget) { W.noche }
                .widgetURL(URL(string: "vector://hangar"))
        }
        .configurationDisplayName("Vencimientos")
        .description("Tu CMA, tu licencia y tus habilitaciones: cuántos días faltan para que venzan.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct VistaVencimientos: View {
    @Environment(\.widgetFamily) private var familia
    let foto: Instantanea?
    let ahora: Date

    /// Lo que tiene fecha, de lo más cercano a lo más lejano; después lo que no (la experiencia reciente).
    private var items: [FotoVencimiento] {
        let todos = foto?.vencimientos ?? []
        let conFecha = todos.filter { $0.dias(ahora) != nil }.sorted { ($0.dias(ahora) ?? 0) < ($1.dias(ahora) ?? 0) }
        return conFecha + todos.filter { $0.dias(ahora) == nil }
    }

    private var documentos: [FotoVencimiento] { items.filter { $0.dias(ahora) != nil } }

    var body: some View {
        if foto == nil {
            if familia.esAccesorio { Text("Abrí Vector") } else { SinFoto() }
        } else if items.isEmpty {
            if familia.esAccesorio { Text("Sin vencimientos") } else { SinFoto(texto: "Cargá tu CMA y tu licencia en el Hangar para ver cuándo vencen.") }
        } else {
            switch familia {
            case .accessoryInline:
                if let d = documentos.first { Text("\(d.etiqueta): \(d.texto(ahora).lowercased())") } else { Text("Vencimientos al día") }
            case .accessoryCircular:
                if let d = documentos.first, let dias = d.dias(ahora) {
                    VStack(spacing: 0) {
                        Text(abreviar(d.etiqueta)).font(.system(size: 9, weight: .semibold))
                        Text(dias < 0 ? "!" : "\(min(dias, 999))").font(.system(.title3, design: .rounded).weight(.bold)).minimumScaleFactor(0.5)
                        Text(dias < 0 ? "vencido" : "días").font(.system(size: 8))
                    }
                    .widgetAccentable()
                } else {
                    Image(systemName: "checkmark.seal")
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vencimientos").font(.caption.weight(.semibold)).widgetAccentable()
                    ForEach(Array(items.prefix(2))) { v in
                        HStack {
                            Text(v.etiqueta).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(v.texto(ahora)).monospacedDigit()
                        }
                        .font(.caption2)
                    }
                }
            case .systemMedium:
                VStack(alignment: .leading, spacing: 7) {
                    HStack { Rotulo(texto: "Vencimientos"); Spacer(); PieFoto(foto: foto!) }
                    ForEach(Array(items.prefix(4))) { fila($0) }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
            default:
                chico.foregroundStyle(.white)
            }
        }
    }

    /// El más cercano en grande y, abajo, el que le sigue.
    private var chico: some View {
        VStack(alignment: .leading, spacing: 4) {
            Rotulo(texto: "Vencimientos")
            if let d = items.first {
                Text(d.etiqueta).font(.system(size: 12, weight: .semibold)).lineLimit(1).padding(.top, 4)
                Text(d.texto(ahora)).font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(W.color(d.tonoHoy(ahora))).lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
            ForEach(Array(items.dropFirst().prefix(2))) { v in
                HStack(spacing: 4) {
                    Circle().fill(W.color(v.tonoHoy(ahora))).frame(width: 5, height: 5)
                    Text(v.etiqueta).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(v.texto(ahora)).monospacedDigit().foregroundStyle(W.tenue).lineLimit(1)
                }
                .font(.system(size: 10))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fila(_ v: FotoVencimiento) -> some View {
        HStack(spacing: 8) {
            Circle().fill(W.color(v.tonoHoy(ahora))).frame(width: 7, height: 7)
            Text(v.etiqueta).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer(minLength: 6)
            Text(v.texto(ahora)).font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(v.tonoHoy(ahora) == "ok" ? .white : W.color(v.tonoHoy(ahora)))
                .lineLimit(1)
        }
    }

    /// "CMA", "LIC", "HAB": tres letras para el círculo de la pantalla bloqueada.
    private func abreviar(_ s: String) -> String {
        let limpio = s.trimmingCharacters(in: .whitespaces)
        if limpio.count <= 4 { return limpio.uppercased() }
        return String(limpio.prefix(3)).uppercased()
    }
}
