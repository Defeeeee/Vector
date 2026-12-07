import SwiftUI

/// Como Ajustes de iOS: el perfil arriba, lo que sigue en la web y cerrar sesión.
struct CuentaView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var perfil: Perfil?
    @State private var confirmarSalida = false

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }
    private var nombre: String { [perfil?.first_name, perfil?.last_name].compactMap { $0 }.joined(separator: " ") }
    private var iniciales: String { [perfil?.first_name, perfil?.last_name].compactMap { $0?.first.map(String.init) }.joined() }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Text(iniciales.isEmpty ? "?" : iniciales)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Tema.noche)
                        .frame(width: 60, height: 60)
                        .background(Tema.cian.gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(nombre.isEmpty ? "Tu cuenta" : nombre).font(.title3.weight(.semibold))
                        Text([perfil?.handle.map { "@\($0)" }, perfil?.license_type].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Tema.tarjeta)

            Section("Herramientas") {
                NavigationLink { ChecklistsView() } label: { Label("Checklists", systemImage: "checklist") }
                NavigationLink { PesoBalanceoView() } label: { Label("Peso y balanceo", systemImage: "scalemass") }
                NavigationLink { PierneraView() } label: { Label("Piernera", systemImage: "pencil.and.scribble") }
            }
            .listRowBackground(Tema.tarjeta)

            Section {
                enlace("Registrar un vuelo", "plus.circle.fill", .green, "dashboard/log-flight")
                enlace("Mapa y Volar", "map.fill", .blue, "dashboard/mapa")
                enlace("Plan de vuelo", "doc.text.fill", .orange, "dashboard/plan-de-vuelo")
                enlace("Aeródromos", "mappin.and.ellipse", .red, "dashboard/airports")
                enlace("Hangar", "airplane", .indigo, "dashboard/settings")
            } header: {
                Text("En la web")
            } footer: {
                Text("Se abren en vectoraero.ar mientras llegan a la app.")
            }
            .listRowBackground(Tema.tarjeta)

            Section {
                Button(role: .destructive) { confirmarSalida = true } label: {
                    Label("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("Vector para iOS \(version) · en desarrollo")
            }
            .listRowBackground(Tema.tarjeta)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Cuenta")
        .confirmationDialog("¿Cerrar sesión en este dispositivo?", isPresented: $confirmarSalida, titleVisibility: .visible) {
            Button("Cerrar sesión", role: .destructive) { sesion.salir() }
        }
        .task { perfil = try? await sesion.perfil() }
    }

    private func enlace(_ titulo: String, _ icono: String, _ color: Color, _ ruta: String) -> some View {
        Link(destination: Config.web.appending(path: ruta)) {
            HStack(spacing: 12) {
                Image(systemName: icono)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(titulo)
                Spacer()
                Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .tint(.primary)
    }
}
