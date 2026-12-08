import SwiftUI

/// Las secciones. En el iPad, `sidebarAdaptable` las pone en la barra lateral, como la compu.
struct PrincipalView: View {
    @StateObject private var navegacion = Navegacion(pestana: PrincipalView.inicial)
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var atajos = Atajos.shared
    @State private var registrar = false
    @State private var resumen = false

    var body: some View {
        TabView(selection: $navegacion.pestana) {
            Tab("Inicio", systemImage: "house.fill", value: 0) {
                NavigationStack { InicioView() }
            }
            Tab("Bitácora", systemImage: "book.closed.fill", value: 1) {
                NavigationStack { BitacoraView() }
            }
            Tab("Mapa", systemImage: "map.fill", value: 4) {
                NavigationStack { MapaView(irAVolar: { navegacion.pestana = 2 }) }.id(navegacion.reinicioMapa)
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
        .environmentObject(navegacion)
        // Grabando, el modo vuelo tapa todo; al terminar se vuelve a Volar con el resumen.
        .fullScreenCover(isPresented: Binding(get: { grabador.estado != .quieto }, set: { _ in })) {
            PantallaDeVuelo().preferredColorScheme(.dark)
        }
        .onChange(of: grabador.estado) { if grabador.estado != .quieto { navegacion.pestana = 2 } }
        .onAppear {
            if grabador.estado != .quieto { navegacion.pestana = 2 }
            atender(atajos.pedido)
        }
        // Siri, Spotlight o el botón de Acción (`Core/Atajos.swift`).
        .onChange(of: atajos.pedido) { atender(atajos.pedido) }
        .sheet(isPresented: $registrar) {
            NavigationStack { RegistrarVueloView(modo: .nuevo(nil)) }
        }
        .sheet(isPresented: $resumen) {
            NavigationStack {
                ResumenView().toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Listo") { resumen = false } }
                }
            }
        }
    }

    private func atender(_ p: Atajos.Pedido?) {
        guard let p else { return }
        atajos.pedido = nil
        switch p {
        case .registrar: navegacion.pestana = 0; registrar = true
        case .volar: navegacion.pestana = 2
        case .mapa: navegacion.pestana = 4
        case .resumen: resumen = true
        }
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
