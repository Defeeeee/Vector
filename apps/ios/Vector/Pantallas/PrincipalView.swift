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
            // La búsqueda de aeródromos es la pestaña de buscar de iOS, aparte de las secciones. La cuenta
            // se abre desde el inicio: con seis pestañas, iOS las metía en «More».
            Tab("Aeródromos", systemImage: "magnifyingglass", value: 5, role: .search) {
                NavigationStack { AerodromosView() }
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
        return Int(Config.desarrollo("VECTOR_PESTANA") ?? "") ?? 0
        #else
        return 0
        #endif
    }
}
