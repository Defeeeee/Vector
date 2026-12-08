import SwiftUI

/// Como Ajustes de iOS: el perfil arriba, todo lo que no es pestaña (Resumen, herramientas, red,
/// Hangar) y cerrar sesión. Lo que sólo anda en la web (el CAD, el importador) abre vectoraero.ar.
struct CuentaView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var perfil: Perfil?
    @State private var confirmarSalida = false
    @ObservedObject private var avisos = AvisosPush.shared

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

            Section("Bitácora") {
                pantalla("Resumen y Tu año", "chart.bar.xaxis", .teal) { ResumenView() }
                pantalla("Firmas y libro en PDF", "signature", .brown) { FirmasView() }
                enlace("Pasar al CAD", "arrow.up.doc.fill", .gray, "dashboard/history/cad")
            }
            .listRowBackground(Tema.tarjeta)

            Section("Herramientas") {
                pantalla("Checklists", "checklist", .green) { ChecklistsView() }
                pantalla("Peso y balanceo", "scalemass.fill", .orange) { PesoBalanceoView() }
                pantalla("Piernera", "pencil.and.scribble", .yellow) { PierneraView() }
            }
            .listRowBackground(Tema.tarjeta)

            Section("Pilotos") {
                pantalla("La red", "person.2.fill", .blue) { RedView() }
                pantalla("Actividad", "bell.fill", .red) { ActividadView() }
                pantalla("Vector Tracker", "location.north.circle.fill", .cyan) { TrackerView() }
            }
            .listRowBackground(Tema.tarjeta)

            if AvisosPush.disponible {
                Section {
                    filaAvisos
                } header: {
                    Text("Avisos")
                } footer: {
                    Text("Cuando te siguen, te aplauden o te comentan, cuando la oficina contesta un plan, cuando tu libro importado está listo y cuando te comparten un vuelo. Nunca datos de tu bitácora.")
                }
                .listRowBackground(Tema.tarjeta)
            }

            Section {
                pantalla("Hangar", "airplane", .indigo) { HangarView() }
                enlace("Importar el libro", "square.and.arrow.down.fill", .purple, "dashboard/log-flight/import")
            } header: {
                Text("Tu cuenta")
            } footer: {
                Text("Pasar al CAD y el importador se abren en vectoraero.ar: el CAD necesita la extensión en la compu y el libro se sube desde ahí.")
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
        .navigationTitle("Más")
        .confirmationDialog("¿Cerrar sesión en este dispositivo?", isPresented: $confirmarSalida, titleVisibility: .visible) {
            Button("Cerrar sesión", role: .destructive) { Task { await sesion.cerrarSesion() } }
        }
        .task { perfil = try? await sesion.perfil() }
        .task { await avisos.leerPermiso() }
        // Al volver de Ajustes con el permiso cambiado.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await avisos.alEntrar() }
        }
    }

    /// Prender los avisos (el cartel de iOS, una sola vez), o ir a Ajustes si se dijo que no.
    @ViewBuilder
    private var filaAvisos: some View {
        if avisos.prendidos {
            HStack(spacing: 12) {
                cuadradito("bell.badge.fill", .red)
                Text("Avisos prendidos")
                Spacer()
                Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(Tema.cian)
            }
        } else if avisos.permiso == .denied {
            Button {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                HStack(spacing: 12) {
                    cuadradito("bell.slash.fill", .gray)
                    Text("Prendelos en Ajustes")
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .tint(.primary)
        } else {
            Button { Task { await avisos.pedir() } } label: {
                HStack(spacing: 12) {
                    cuadradito("bell.fill", .red)
                    Text("Prender los avisos")
                }
            }
            .tint(.primary)
        }
    }

    private func pantalla<D: View>(_ titulo: String, _ icono: String, _ color: Color, @ViewBuilder destino: @escaping () -> D) -> some View {
        NavigationLink { destino() } label: {
            HStack(spacing: 12) {
                cuadradito(icono, color)
                Text(titulo)
            }
        }
    }

    private func cuadradito(_ icono: String, _ color: Color) -> some View {
        Image(systemName: icono)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
