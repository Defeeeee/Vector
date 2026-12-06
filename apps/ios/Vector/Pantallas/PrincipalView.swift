import SwiftUI

/// Las secciones. En el iPad, `sidebarAdaptable` las pone en la barra lateral, como la compu.
struct PrincipalView: View {
    @State private var pestana = PrincipalView.inicial

    var body: some View {
        TabView(selection: $pestana) {
            Tab("Inicio", systemImage: "house.fill", value: 0) {
                NavigationStack { InicioView() }
            }
            Tab("Bitácora", systemImage: "book.closed.fill", value: 1) {
                NavigationStack { BitacoraView() }
            }
            Tab("Cuenta", systemImage: "person.crop.circle.fill", value: 2) {
                NavigationStack { CuentaView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    /// En desarrollo, `VECTOR_PESTANA=1` abre en la bitácora (para las capturas con `simctl`).
    private static var inicial: Int {
        #if DEBUG
        return Int(ProcessInfo.processInfo.environment["VECTOR_PESTANA"] ?? "") ?? 0
        #else
        return 0
        #endif
    }
}
