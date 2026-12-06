import SwiftUI

@main
struct VectorApp: App {
    @StateObject private var sesion = Sesion()

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environmentObject(sesion)
                .preferredColorScheme(.dark)
                .tint(Tema.cian)
        }
    }
}

/// Lo primero que se ve: la marca mientras se lee el llavero, el ingreso o la app.
struct RaizView: View {
    @EnvironmentObject var sesion: Sesion

    var body: some View {
        ZStack {
            Tema.noche.ignoresSafeArea()
            switch sesion.estado {
            case .cargando:
                Image("Isotipo").resizable().scaledToFit().frame(width: 72)
            case .afuera:
                IngresoView()
            case .adentro:
                PrincipalView()
            }
        }
        .task { await sesion.arrancar() }
    }
}
