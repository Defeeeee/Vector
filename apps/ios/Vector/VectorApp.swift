import SwiftUI

@main
struct VectorApp: App {
    @StateObject private var sesion = Sesion()
    /// Vive arriba de todo: si la app se abrió grabando (iOS la cerró en vuelo), retoma sola.
    @StateObject private var grabador = Grabador()

    init() { Tema.aplicarALaBarra() }

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environmentObject(sesion)
                .environmentObject(grabador)
                .preferredColorScheme(.dark)
                .tint(Tema.cian)
        }
    }
}

/// Lo primero que se ve: la marca mientras se lee el llavero, el ingreso o la app.
struct RaizView: View {
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        ZStack {
            Tema.noche.ignoresSafeArea()
            switch sesion.estado {
            case .cargando:
                Image("Isotipo").resizable().scaledToFit().frame(width: 72)
            case .afuera where grabador.estado != .quieto:
                // Grabando un vuelo no se pide la sesión: en el aire puede no haber red para renovarla.
                PantallaDeVuelo()
            case .afuera:
                IngresoView()
            case .adentro:
                PrincipalView()
            }
        }
        .task {
            grabador.sesion = sesion
            await sesion.arrancar()
            await DatosParaVolar.shared.actualizarSiHaceFalta()
            #if DEBUG
            // Para probar compartir sin tocar la pantalla (con VECTOR_GRABAR).
            if Config.desarrollo("VECTOR_COMPARTIR") != nil, grabador.compartido == nil,
               let c = try? await sesion.crearSeguimiento(ruta: grabador.track?.ruta ?? "", avion: nil) {
                grabador.compartir(.init(id: c.id, token: c.token))
            }
            #endif
        }
    }
}
