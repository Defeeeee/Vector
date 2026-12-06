import SwiftUI

/// Las secciones. En el iPad, `sidebarAdaptable` las pone en la barra lateral, como la compu.
struct PrincipalView: View {
    @State private var pestana = PrincipalView.inicial
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        TabView(selection: $pestana) {
            Tab("Inicio", systemImage: "house.fill", value: 0) {
                NavigationStack { InicioView() }
            }
            Tab("Bitácora", systemImage: "book.closed.fill", value: 1) {
                NavigationStack { BitacoraView() }
            }
            Tab("Mapa", systemImage: "map.fill", value: 4) {
                NavigationStack { MapaView(irAVolar: { pestana = 2 }) }
            }
            Tab("Volar", systemImage: "location.north.line.fill", value: 2) {
                NavigationStack { VolarView() }
            }
            Tab("Cuenta", systemImage: "person.crop.circle.fill", value: 3) {
                NavigationStack { CuentaView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Grabando, el modo vuelo tapa todo; al terminar se vuelve a Volar con el resumen.
        .fullScreenCover(isPresented: Binding(get: { grabador.estado != .quieto }, set: { _ in })) {
            PantallaDeVuelo().preferredColorScheme(.dark)
        }
        .onChange(of: grabador.estado) { if grabador.estado != .quieto { pestana = 2 } }
        .onAppear { if grabador.estado != .quieto { pestana = 2 } }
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
