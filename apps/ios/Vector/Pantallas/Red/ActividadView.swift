import SwiftUI

/// La Actividad, como la pestaña de Pilotos de la web: las solicitudes para seguirte (sin esta lista un
/// perfil privado no tiene dónde aceptar a nadie) y lo que pasó con lo tuyo —quién te siguió, aplaudió o
/// comentó—, con lo nuevo resaltado. Viene armada de `/api/app/actividad`.
///
/// **Leer no marca nada** (invariante 15): lo visto se marca con un `POST` aparte, recién con la lista a
/// la vista. Lo resaltado se congela al abrir, como en la web: si no, se apagaría en el mismo instante.
struct ActividadView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var actividad: ActividadRed?
    @State private var error: String?
    @State private var nuevos: Set<EventoRed>?
    @State private var contestando: String?
    @State private var falla: String?

    var body: some View {
        List {
            if let a = actividad {
                if a.handle == nil {
                    ContentUnavailableView {
                        Label("Para tener actividad, elegí tu @", systemImage: "at")
                    } description: {
                        Text("Se elige en la web, en Pilotos.")
                    } actions: {
                        Link("Elegir mi @ en vectoraero.ar", destination: Config.web.appending(path: "dashboard/pilotos"))
                            .buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    solicitudes(a)
                    eventos(a)
                }
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos cargar tu actividad", systemImage: "wifi.exclamationmark")
                } description: { Text(error) } actions: {
                    Button("Reintentar") { Task { await cargar() } }.buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Actividad")
        .refreshable { await cargar() }
        .task { if actividad == nil { await cargar() } }
        // La primera vez en la red, el cartel de los avisos (te siguen, aplauden, comentan): con contexto.
        .task { await AvisosPush.shared.pedirSiHaceFalta() }
        .alert("No se pudo", isPresented: Binding(get: { falla != nil }, set: { if !$0 { falla = nil } })) {
            Button("Entendido", role: .cancel) {}
        } message: { Text(falla ?? "") }
    }

    @ViewBuilder
    private func solicitudes(_ a: ActividadRed) -> some View {
        if let lista = a.solicitudes {
            if !lista.isEmpty {
                Section {
                    ForEach(lista) { p in
                        HStack(spacing: 12) {
                            NavigationLink { PerfilPilotoView(handle: p.handle) } label: {
                                HStack(spacing: 12) { AvatarPiloto(autor: p.autor); NombrePiloto(autor: p.autor) }
                            }
                            if contestando == p.handle {
                                ProgressView()
                            } else {
                                Button("Aceptar") { Task { await contestar(p.handle, true) } }
                                    .buttonStyle(.borderedProminent).controlSize(.small)
                                Button { Task { await contestar(p.handle, false) } } label: { Image(systemName: "xmark") }
                                    .buttonStyle(.bordered).controlSize(.small)
                                    .accessibilityLabel("Rechazar")
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                } header: {
                    encabezado("Quieren seguirte", detalle: "Tu perfil es privado: hasta que los aceptes no ven tus horas ni lo que publicás.")
                }
            }
        } else {
            Label("No pudimos cargar tus solicitudes.", systemImage: "wifi.exclamationmark")
                .foregroundStyle(Tema.aviso).listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func eventos(_ a: ActividadRed) -> some View {
        Section {
            if let lista = a.eventos {
                if lista.isEmpty {
                    Text("Todavía no hay actividad. Cuando alguien te siga, o aplauda o comente lo que publicás, lo vas a ver acá.")
                        .font(.callout).foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
                ForEach(Array(lista.enumerated()), id: \.offset) { _, e in
                    NavigationLink { PerfilPilotoView(handle: e.piloto.handle) } label: { FilaEvento(e: e, nuevo: nuevos?.contains(e) ?? false) }
                        .listRowBackground(Color.clear)
                }
            } else {
                Label("No pudimos cargar tu actividad.", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(Tema.aviso).listRowBackground(Color.clear)
            }
        } header: {
            encabezado("Lo último", detalle: nil)
        }
    }

    private func encabezado(_ titulo: String, detalle: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Rotulo(titulo)
            if let detalle { Text(detalle).font(.footnote).foregroundStyle(.secondary).textCase(nil) }
        }
        .padding(.top, 12)
    }

    private func cargar() async {
        do {
            let a = try await sesion.actividad()
            // Lo resaltado se fija la primera vez: lo que era nuevo al abrir sigue resaltado aunque ya se marcó.
            if nuevos == nil { nuevos = Set((a.eventos ?? []).filter(\.nuevo)) }
            actividad = a
            error = nil
            if a.hayNuevo { await sesion.marcarActividadVista() }
        } catch {
            if actividad == nil { self.error = error.localizedDescription }
        }
    }

    private func contestar(_ handle: String, _ aceptar: Bool) async {
        contestando = handle
        defer { contestando = nil }
        do {
            try await sesion.contestarSolicitud(handle, aceptar: aceptar)
            await cargar()
        } catch {
            falla = error.localizedDescription
        }
    }
}

private struct FilaEvento: View {
    let e: EventoRed
    let nuevo: Bool

    private var icono: String {
        switch e.tipo {
        case "seguidor": "person.fill.checkmark"
        case "solicitud": "person.badge.plus"
        case "aplauso": "hands.clap.fill"
        default: "bubble.left.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarPiloto(autor: e.piloto)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: icono)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(nuevo ? Tema.noche : .secondary)
                        .frame(width: 18, height: 18)
                        .background(nuevo ? Tema.cian : Tema.tarjetaAlta, in: Circle())
                        .offset(x: 4, y: 4)
                }
            VStack(alignment: .leading, spacing: 3) {
                (Text(e.piloto.nombre).fontWeight(.semibold) + Text(" \(e.frase)"))
                    .font(.subheadline)
                    .foregroundStyle(nuevo ? .primary : .secondary)
                if let c = e.cita {
                    Text("“\(c)”").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(e.fecha).font(Tema.mono(11)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if nuevo {
                Circle().fill(Tema.cian).frame(width: 8, height: 8).padding(.top, 6).accessibilityLabel("Nuevo")
            }
        }
        .padding(.vertical, 4)
    }
}
