import ActivityKit
import SwiftUI
import WidgetKit

@main
struct VectorWidgets: WidgetBundle {
    var body: some Widget {
        VueloEnCurso()
        PuedoVolar()
        CaminoLicencia()
        Vencimientos()
        LoQueTeQueda()
        TusHoras()
        TusVuelos()
        ClimaAerodromo()
        ControlVolar()
        ControlRegistrar()
    }
}

private let cian = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)
private let naranja = Color(red: 0.98, green: 0.65, blue: 0.25)
private let rojo = Color(red: 0.97, green: 0.44, blue: 0.44)

/// El vuelo grabándose, en la pantalla bloqueada y en la Dynamic Island.
struct VueloEnCurso: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ActividadVuelo.self) { ctx in
            PantallaBloqueada(a: ctx.attributes, e: ctx.state)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(cian)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(ctx.attributes.ruta.isEmpty ? "Vuelo" : ctx.attributes.ruta, systemImage: "airplane")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(cian)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: ctx.attributes.inicio...Date.distantFuture, countsDown: false)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        Cifras(e: ctx.state)
                        if let aviso = ctx.state.aviso {
                            Text(aviso).font(.caption2.weight(.semibold)).foregroundStyle(naranja).lineLimit(2)
                        } else if let p = ctx.state.proximo {
                            Text(p).font(.caption2.weight(.semibold)).foregroundStyle(cian).lineLimit(1)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: ctx.state.aviso != nil ? "exclamationmark.triangle.fill" : ctx.state.sinGps ? "location.slash.fill" : "airplane")
                    .foregroundStyle(ctx.state.aviso != nil ? naranja : ctx.state.sinGps ? rojo : cian)
            } compactTrailing: {
                Text(ctx.state.gsKt.map { "\($0) kt" } ?? "—")
                    .font(.caption.monospacedDigit().weight(.semibold))
            } minimal: {
                Image(systemName: "airplane").foregroundStyle(cian)
            }
        }
    }
}

private struct PantallaBloqueada: View {
    let a: ActividadVuelo
    let e: ActividadVuelo.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(a.ruta.isEmpty ? "Grabando el vuelo" : a.ruta, systemImage: "airplane")
                    .font(.headline)
                    .foregroundStyle(cian)
                    .lineLimit(1)
                Spacer()
                Text(timerInterval: a.inicio...Date.distantFuture, countsDown: false)
                    .font(.headline.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90, alignment: .trailing)
            }
            Cifras(e: e)
            if let aviso = e.aviso {
                Label(aviso, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(naranja)
                    .lineLimit(2)
            } else if let p = e.proximo {
                Label(p, systemImage: "arrow.forward.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(cian)
                    .lineLimit(1)
            }
        }
        .padding(16)
        .foregroundStyle(.white)
    }
}

private struct Cifras: View {
    let e: ActividadVuelo.ContentState

    var body: some View {
        HStack(spacing: 0) {
            cifra("GS", e.gsKt.map(String.init) ?? "—", "kt")
            cifra("ALT", e.altFt.map { $0.formatted(.number.locale(Locale(identifier: "es_AR"))) } ?? "—", "ft")
            if e.compartiendo {
                cifra("MIRANDO", "\(e.mirando)", nil)
            } else {
                cifra("ATERR.", "\(e.aterrizajes)", nil)
            }
            if e.sinGps {
                Label("Sin GPS", systemImage: "location.slash.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(rojo)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func cifra(_ rotulo: String, _ valor: String, _ unidad: String?) -> some View {
        VStack(spacing: 1) {
            Text(rotulo).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(valor).font(.title3.weight(.bold).monospacedDigit())
                if let unidad { Text(unidad).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
