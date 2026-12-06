import SwiftUI

/// Las secciones. En el iPad, `sidebarAdaptable` las pone en la barra lateral, como la compu.
struct PrincipalView: View {
    var body: some View {
        TabView {
            Tab("Inicio", systemImage: "square.grid.2x2") {
                NavigationStack { InicioView() }
            }
            Tab("Bitácora", systemImage: "clock.arrow.circlepath") {
                NavigationStack { BitacoraView() }
            }
            Tab("Cuenta", systemImage: "person.crop.circle") {
                NavigationStack { CuentaView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}
