import SwiftUI

struct CuentaView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var perfil: Perfil?

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        List {
            if let p = perfil {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text([p.first_name, p.last_name].compactMap { $0 }.joined(separator: " "))
                            .font(Tema.display(22)).foregroundStyle(Tema.texto)
                        Text([p.handle.map { "@\($0)" }, p.license_type].compactMap { $0 }.joined(separator: " · "))
                            .font(Tema.mono(12)).foregroundStyle(Tema.apagado)
                    }
                    .padding(.vertical, 6)
                }
            }
            Section("Todavía en la web") {
                Link("Registrar un vuelo", destination: Config.web.appending(path: "dashboard/log-flight"))
                Link("El Mapa y Volar", destination: Config.web.appending(path: "dashboard/mapa"))
                Link("Plan de vuelo", destination: Config.web.appending(path: "dashboard/plan-de-vuelo"))
                Link("El Hangar", destination: Config.web.appending(path: "dashboard/settings"))
            }
            Section {
                Button("Cerrar sesión", role: .destructive) { sesion.salir() }
            } footer: {
                Text("Vector para iOS \(version) · en desarrollo").font(Tema.mono(11))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Cuenta")
        .task { perfil = try? await sesion.perfil() }
    }
}
