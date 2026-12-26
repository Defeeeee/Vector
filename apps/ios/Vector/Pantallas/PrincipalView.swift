import SwiftUI

/// Las secciones. En el iPad, `sidebarAdaptable` las pone en la barra lateral, como la compu.
struct PrincipalView: View {
    @StateObject private var navegacion = Navegacion(pestana: PrincipalView.inicial)
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var atajos = Atajos.shared
    @State private var registrar = false
    @State private var resumen = false
    /// La pantalla que pidió un aviso push (`Atajos.pedido(paraAviso:)`).
    @State private var deAviso: PantallaDeAviso?
    @Environment(\.openURL) private var abrirURL

    var body: some View {
        TabView(selection: $navegacion.pestana) {
            Tab("Inicio", systemImage: "house.fill", value: 0) {
                NavigationStack { InicioView() }.toolbarVisibility(barra, for: .tabBar)
            }
            Tab("Bitácora", systemImage: "book.closed.fill", value: 1) {
                NavigationStack { BitacoraView() }.toolbarVisibility(barra, for: .tabBar)
            }
            Tab("Mapa", systemImage: "map.fill", value: 4) {
                NavigationStack { MapaView() }.toolbarVisibility(barra, for: .tabBar)
            }
            Tab("Planes", systemImage: "doc.text.fill", value: 2) {
                NavigationStack { PlanesView() }.toolbarVisibility(barra, for: .tabBar)
            }
            // La búsqueda de aeródromos es la pestaña de buscar de iOS, aparte de las secciones. La cuenta
            // se abre desde el inicio: con seis pestañas, iOS las metía en «More».
            Tab("Aeródromos", systemImage: "magnifyingglass", value: 5, role: .search) {
                NavigationStack { AerodromosView() }.toolbarVisibility(barra, for: .tabBar)
            }
        }
        // Sin barra lateral: apaisado, el iPad la abría sola encima del Mapa, que no lleva pestañas.
        .tabViewStyle(.tabBarOnly)
        .environmentObject(navegacion)
        // El vuelo se ve en el Mapa; las demás pestañas (la ficha de un aeródromo, el plan) quedan a mano.
        .onChange(of: grabador.estado) { if grabador.estado == .grabando { navegacion.pestana = 4 } }
        .onAppear {
            if grabador.estado != .quieto { navegacion.pestana = 4 }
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
        .sheet(item: $deAviso) { p in
            NavigationStack {
                p.vista.toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Listo") { deAviso = nil } }
                }
            }
            // El plan pide la navegación («Abrir en el Mapa»); la hoja no la hereda de la TabView.
            .environmentObject(navegacion)
        }
        .onChange(of: navegacion.pestana) { if deAviso != nil, navegacion.pestana == 4 { deAviso = nil } }
    }

    /// El Mapa va sin pestañas (se sale por Menú). Depende de la sección y no de la pantalla: puesto sólo en
    /// el Mapa, el iPad la dejaba a la vista cuando se llegaba desde otra sección.
    private var barra: Visibility { navegacion.pestana == 4 ? .hidden : .visible }

    private func atender(_ p: Atajos.Pedido?) {
        guard let p else { return }
        atajos.pedido = nil
        switch p {
        case .registrar: navegacion.pestana = 0; registrar = true
        case .volar: navegacion.pestana = 4; navegacion.pedirVolar = true
        case .mapa: navegacion.pestana = 4
        case .resumen: resumen = true
        case .bitacora: navegacion.pestana = 1
        case .aerodromo(let icao): deAviso = .aerodromo(icao)
        // Un aviso push (`Core/AvisosPush.swift`).
        case .red: deAviso = .red
        case .actividad: deAviso = .actividad
        case .hangar: deAviso = .hangar
        case .piloto(let handle): deAviso = .piloto(handle)
        case .plan(let id): deAviso = .plan(id)
        case .web(let url): abrirURL(url)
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

/// Lo que abre un aviso push, en una hoja arriba de la pestaña en la que estaba.
enum PantallaDeAviso: Identifiable {
    case red, actividad, hangar
    case piloto(String)
    case plan(String)
    case aerodromo(String)

    var id: String {
        switch self {
        case .red: "red"
        case .actividad: "actividad"
        case .hangar: "hangar"
        case .piloto(let h): "piloto-\(h)"
        case .plan(let id): "plan-\(id)"
        case .aerodromo(let icao): "aerodromo-\(icao)"
        }
    }

    @MainActor @ViewBuilder
    var vista: some View {
        switch self {
        case .red: RedView()
        case .actividad: ActividadView()
        case .hangar: HangarView()
        case .piloto(let handle): PerfilPilotoView(handle: handle)
        case .plan(let id): PlanView(id: id, titulo: "Plan de vuelo")
        case .aerodromo(let icao): AerodromoView(icao: icao)
        }
    }
}
