import AppIntents
import SwiftUI
import WidgetKit

/// Los controles de iOS 18: en el Centro de control, la pantalla bloqueada o el botón de Acción. Cada uno abre
/// la app en su pantalla con un `vector://…` (`Atajos.pedido(paraURL:)`).
struct ControlVolar: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ar.vectoraero.ios.control.volar") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "vector://volar")!)) {
                Label("Volar", systemImage: "location.north.line.fill")
            }
        }
        .displayName("Volar con Vector")
        .description("Abre la pantalla de vuelo para grabar el recorrido.")
    }
}

struct ControlRegistrar: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ar.vectoraero.ios.control.registrar") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "vector://registrar")!)) {
                Label("Registrar vuelo", systemImage: "plus.circle.fill")
            }
        }
        .displayName("Registrar un vuelo")
        .description("Abre Vector en Registrar vuelo.")
    }
}
