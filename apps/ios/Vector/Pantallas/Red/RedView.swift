import SwiftUI

/// La red de pilotos, como `/dashboard/pilotos` de la web (plan 12, Fase 5): tu perfil arriba (el @, la
/// licencia, las cinco horas agregadas y los contadores) y el feed de lo que publican los pilotos que
/// seguís, con fotos, aplausos y comentarios. Buscar y publicar, en la barra. Todo viene armado de
/// `/api/app/red`: las fechas escritas y el botón de seguir decidido por la web.
struct RedView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var red: InicioRed?
    @State private var publicaciones: [PublicacionRed] = []
    @State private var siguiente: String?
    @State private var error: String?
    @State private var publicando = false
    @State private var cargandoMas = false

    var body: some View {
        ScrollView {
            if let red {
                if red.handle == nil {
                    sinHandle.padding(.top, 60)
                } else {
                    contenido(red)
                }
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos cargar la Red", systemImage: "wifi.exclamationmark")
                } description: { Text(error) } actions: {
                    Button("Reintentar") { Task { await cargar() } }.buttonStyle(.borderedProminent)
                }
                .padding(.top, 80)
            } else {
                ProgressView().controlSize(.large).padding(.top, 120)
            }
        }
        .background(Tema.noche)
        .navigationTitle("Red")
        .toolbar {
            if red?.handle != nil {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink { BuscarPilotosView() } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Buscar pilotos")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { publicando = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Publicar")
                }
            }
        }
        .sheet(isPresented: $publicando) {
            NavigationStack {
                PublicarView { p in withAnimation(.snappy) { publicaciones.insert(p, at: 0) } }
            }
        }
        .refreshable { await cargar() }
        .task { if red == nil { await cargar() } }
        // La primera vez en la red, el cartel de los avisos (te siguen, aplauden, comentan): con contexto.
        .task { await AvisosPush.shared.pedirSiHaceFalta() }
    }

    private var sinHandle: some View {
        ContentUnavailableView {
            Label("Elegí tu @", systemImage: "at")
        } description: {
            Text("Para estar en la red de pilotos necesitás tu @. Se elige en la web, en Pilotos.")
        } actions: {
            Link("Elegir mi @ en vectoraero.ar", destination: Config.web.appending(path: "dashboard/pilotos"))
                .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private func contenido(_ r: InicioRed) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let p = r.perfil { miPerfil(p) }
            if r.solicitudes > 0 {
                NavigationLink { ActividadView() } label: {
                    Label(r.solicitudes == 1 ? "1 piloto quiere seguirte" : "\(r.solicitudes) pilotos quieren seguirte", systemImage: "person.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14)
                }
                .tint(Tema.cian)
                .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
            }

            Rotulo("Lo que publican los pilotos que seguís").padding(.top, 24).padding(.bottom, 4)
            if !r.feedDisponible {
                Label("No pudimos cargar las publicaciones.", systemImage: "wifi.exclamationmark")
                    .font(.callout).foregroundStyle(Tema.aviso).padding(.vertical, 16)
            } else if publicaciones.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tu Red está vacía").font(Tema.display(20))
                    Text("Contá tu último vuelo con el lápiz de arriba, o buscá pilotos para seguir.")
                        .font(.callout).foregroundStyle(.secondary)
                    NavigationLink { BuscarPilotosView() } label: { Label("Buscar pilotos", systemImage: "magnifyingglass") }
                        .tint(Tema.cian)
                }
                .padding(.vertical, 16)
            }
            ForEach(publicaciones) { p in
                PublicacionView(p: p) { id in withAnimation { publicaciones.removeAll { $0.id == id } } }.id(p.id)
            }
            if let s = siguiente { BotonVerMas(cargando: cargandoMas) { await mas(s) } }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    private func miPerfil(_ p: PerfilRed) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink { PerfilPilotoView(handle: p.handle) } label: {
                HStack(spacing: 14) {
                    AvatarPiloto(autor: p.autor, tam: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.nombre).font(Tema.display(22))
                        Text(["@\(p.handle)", p.licencia, p.visibilidad == "privado" ? "privado" : "público"].compactMap { $0 }.joined(separator: " · "))
                            .font(Tema.mono(12)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .tint(.primary)
            ContadoresPerfil(seguidores: p.seguidores, siguiendo: p.siguiendo)
            if let h = p.horas { HorasPerfil(horas: h) }
            if let url = URL(string: p.link) {
                ShareLink(item: url, message: Text("Llevo mi bitácora de vuelo en Vector. Sumate y seguime:")) {
                    Label("Invitar a tus compañeros", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(Tema.cian)
            }
        }
        .padding(.vertical, 16)
    }

    private func cargar() async {
        do {
            let r = try await sesion.inicioRed()
            withAnimation(.snappy) {
                red = r
                publicaciones = r.publicaciones
                siguiente = r.siguiente
            }
            error = nil
        } catch {
            if red == nil { self.error = error.localizedDescription }
        }
    }

    private func mas(_ cursor: String) async {
        cargandoMas = true
        defer { cargandoMas = false }
        if let pag = try? await sesion.masDelFeed(antes: cursor) {
            publicaciones += pag.publicaciones.filter { n in !publicaciones.contains { $0.id == n.id } }
            siguiente = pag.siguiente
        }
    }
}
