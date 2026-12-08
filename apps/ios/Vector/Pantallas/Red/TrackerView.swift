import SwiftUI

/// Vector Tracker, como «Compartir tu vuelo» de la web: los vuelos que estás compartiendo, con su link
/// público (`tracker.vectoraero.ar/seguir/<token>`) y quiénes lo ven en el tracker, y quiénes siguen tus
/// vuelos: un link de invitación de un solo uso por persona (vence a los 7 días), con un apodo que sólo
/// ves vos. Viene armado de `/api/app/tracker`; las acciones son las mismas server actions de la web.
///
/// Compartir un vuelo nuevo se hace desde Volar o desde un plan.
struct TrackerView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var datos: TrackerRed?
    @State private var compartidos: [VueloCompartido] = []
    @State private var error: String?
    @State private var falla: String?
    @State private var aviso: String?
    @State private var invitando = false
    @State private var apodoNuevo = ""
    @State private var renombrando: SeguidorTracker?
    @State private var apodo = ""
    @State private var quitando: SeguidorTracker?
    @State private var terminando: VueloCompartido?
    @State private var trabajando: String?
    @State private var recienCreado: String?

    var body: some View {
        List {
            if let d = datos {
                vuelos(d)
                seguidores(d)
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos leer el tracker", systemImage: "wifi.exclamationmark")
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
        .navigationTitle("Vector Tracker")
        .refreshable { await cargar() }
        .task { if datos == nil { await cargar() } }
        .toolbar {
            if datos?.seguidores != nil {
                ToolbarItem(placement: .primaryAction) {
                    if trabajando == "invitar" { ProgressView() } else {
                        Button { apodoNuevo = ""; invitando = true } label: { Image(systemName: "person.badge.plus") }
                            .accessibilityLabel("Invitar a alguien")
                    }
                }
            }
        }
        .alert("Invitar a seguir tus vuelos", isPresented: $invitando) {
            TextField("Apodo (opcional): Mamá, Juan…", text: $apodoNuevo)
            Button("Crear el link") { Task { await invitar() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se arma un link de un solo uso que vence en 7 días. El apodo lo ves sólo vos.")
        }
        .alert("Cambiar el apodo", isPresented: Binding(get: { renombrando != nil }, set: { if !$0 { renombrando = nil } })) {
            TextField("Apodo", text: $apodo)
            Button("Guardar") { if let s = renombrando { Task { await renombrar(s) } } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Lo ves sólo vos.") }
        .confirmationDialog(quitando.map { $0.vinculado ? "¿Quitar a \($0.rotulo)?" : "¿Anular la invitación de \($0.rotulo)?" } ?? "",
                            isPresented: Binding(get: { quitando != nil }, set: { if !$0 { quitando = nil } }), titleVisibility: .visible) {
            if let s = quitando {
                Button(s.vinculado ? "Quitar" : "Anular la invitación", role: .destructive) { Task { await quitar(s) } }
            }
        } message: { Text("Deja de ver tus vuelos al instante.") }
        .confirmationDialog("¿Dejar de compartir \(terminando?.trayecto ?? "este vuelo")?",
                            isPresented: Binding(get: { terminando != nil }, set: { if !$0 { terminando = nil } }), titleVisibility: .visible) {
            if let v = terminando {
                Button("Dejar de compartir", role: .destructive) { Task { await terminar(v) } }
            }
        } message: { Text("El link pasa a decir que el vuelo terminó.") }
        .alert("No se pudo", isPresented: Binding(get: { falla != nil }, set: { if !$0 { falla = nil } })) {
            Button("Entendido", role: .cancel) {}
        } message: { Text(falla ?? "") }
    }

    // MARK: - Lo que estás compartiendo

    @ViewBuilder
    private func vuelos(_ d: TrackerRed) -> some View {
        Section {
            if d.compartidos == nil {
                Label("No pudimos leer lo que estás compartiendo. Probá de nuevo en un rato.", systemImage: "wifi.exclamationmark")
                    .font(.callout).foregroundStyle(Tema.aviso).listRowBackground(Color.clear)
            } else if compartidos.isEmpty {
                Text("No estás compartiendo ningún vuelo. Compartí uno desde Volar o desde un plan de vuelo, y aparece acá con su link.")
                    .font(.callout).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            ForEach(compartidos) { v in
                FilaCompartido(v: v, seguidores: (d.seguidores ?? []).filter(\.vinculado), ocupado: trabajando == v.id,
                               alternar: { id in Task { await alternar(v, id) } }, terminar: { terminando = v })
                    .listRowBackground(Color.clear)
            }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                Rotulo("Lo que estás compartiendo")
                Text("Cualquiera con el link ve el vuelo, sin cuenta. Tus seguidores lo ven además en el tracker, si se lo asignás.")
                    .font(.footnote).foregroundStyle(.secondary).textCase(nil)
            }
            .padding(.top, 12)
        }
    }

    // MARK: - Quiénes siguen tus vuelos

    @ViewBuilder
    private func seguidores(_ d: TrackerRed) -> some View {
        Section {
            if let lista = d.seguidores {
                if lista.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Todavía no invitaste a nadie.").font(.callout).foregroundStyle(.secondary)
                        Button { apodoNuevo = ""; invitando = true } label: { Label("Invitar a alguien", systemImage: "person.badge.plus") }
                            .tint(Tema.cian)
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(lista) { s in
                    FilaSeguidor(s: s, texto: d.textoInvitacion, recien: recienCreado == s.id, ocupado: trabajando == s.id)
                        .listRowBackground(Color.clear)
                        .contextMenu { menu(s) }
                        .swipeActions {
                            Button(s.vinculado ? "Quitar" : "Anular", role: .destructive) { quitando = s }
                            Button("Apodo") { apodo = s.apodo ?? ""; renombrando = s }.tint(.gray)
                        }
                }
            } else {
                Label("No pudimos leer tus seguidores. Probá de nuevo en un rato.", systemImage: "wifi.exclamationmark")
                    .font(.callout).foregroundStyle(Tema.aviso).listRowBackground(Color.clear)
            }
            if let aviso {
                Label(aviso, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(Tema.ok).listRowBackground(Color.clear)
            }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                Rotulo("Quiénes siguen tus vuelos")
                Text("Quien abre tu invitación entra con Google en tracker.vectoraero.ar y ve sólo los vuelos que le asignes.")
                    .font(.footnote).foregroundStyle(.secondary).textCase(nil)
            }
            .padding(.top, 12)
        }
    }

    @ViewBuilder
    private func menu(_ s: SeguidorTracker) -> some View {
        Button("Cambiar el apodo", systemImage: "pencil") { apodo = s.apodo ?? ""; renombrando = s }
        Button(s.vinculado ? "Quitar" : "Anular la invitación", systemImage: "person.badge.minus", role: .destructive) { quitando = s }
    }

    // MARK: - Acciones

    private func cargar() async {
        do {
            let d = try await sesion.tracker()
            datos = d
            compartidos = d.compartidos ?? []
            error = nil
        } catch {
            if datos == nil { self.error = error.localizedDescription }
        }
    }

    private func invitar() async {
        trabajando = "invitar"
        aviso = nil
        defer { trabajando = nil }
        do {
            let s = try await sesion.invitarSeguidor(apodo: apodoNuevo.trimmingCharacters(in: .whitespaces))
            await cargar()
            recienCreado = s.id
            aviso = "Link creado. Tocá «Mandar la invitación» para pasárselo."
        } catch {
            falla = error.localizedDescription
        }
    }

    private func renombrar(_ s: SeguidorTracker) async {
        trabajando = s.id
        defer { trabajando = nil }
        do {
            try await sesion.renombrarSeguidor(s.id, apodo: apodo.trimmingCharacters(in: .whitespaces))
            await cargar()
        } catch {
            falla = error.localizedDescription
        }
    }

    private func quitar(_ s: SeguidorTracker) async {
        trabajando = s.id
        defer { trabajando = nil }
        do {
            try await sesion.quitarSeguidor(s.id)
            await cargar()
        } catch {
            falla = error.localizedDescription
        }
    }

    private func terminar(_ v: VueloCompartido) async {
        trabajando = v.id
        defer { trabajando = nil }
        do {
            try await sesion.dejarDeCompartir(v.id)
            withAnimation { compartidos.removeAll { $0.id == v.id } }
        } catch {
            falla = error.localizedDescription
        }
    }

    /// Prende o apaga a un seguidor en un vuelo: se manda la lista entera, como la web.
    private func alternar(_ v: VueloCompartido, _ id: String) async {
        let lista = v.asignados.contains(id) ? v.asignados.filter { $0 != id } : (v.asignados + [id]).sorted()
        trabajando = v.id
        defer { trabajando = nil }
        do {
            let nuevos = try await sesion.asignarSeguidores(v.id, lista)
            if let i = compartidos.firstIndex(where: { $0.id == v.id }) { compartidos[i].asignados = nuevos }
        } catch {
            falla = error.localizedDescription
        }
    }
}

private struct FilaCompartido: View {
    let v: VueloCompartido
    let seguidores: [SeguidorTracker]
    let ocupado: Bool
    let alternar: (String) -> Void
    let terminar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(v.trayecto).font(Tema.numero(19))
                Spacer()
                Text(v.origen.uppercased()).font(Tema.mono(10, .semibold)).tracking(1).foregroundStyle(Tema.cian)
            }
            if let s = v.salida { Text(s).font(.subheadline) }
            if let detalle = [v.vistas, v.avionTipo].compactMap({ $0 }).joined(separator: " · ").nilSiVacio {
                Text(detalle).font(.footnote).foregroundStyle(.secondary)
            }
            if !seguidores.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(seguidores) { s in
                            let prendido = v.asignados.contains(s.id)
                            Button { alternar(s.id) } label: {
                                Label(s.rotulo, systemImage: prendido ? "checkmark" : "plus")
                                    .font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .foregroundStyle(prendido ? Tema.noche : .secondary)
                                    .background(prendido ? AnyShapeStyle(Tema.cian) : AnyShapeStyle(Color.clear), in: Capsule())
                                    .overlay(Capsule().stroke(Color.white.opacity(prendido ? 0 : 0.2), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(ocupado)
                            .accessibilityLabel(prendido ? "\(s.rotulo) ve este vuelo" : "Mostrarle este vuelo a \(s.rotulo)")
                        }
                        if ocupado { ProgressView().controlSize(.small) }
                    }
                }
            }
            HStack(spacing: 18) {
                if let url = URL(string: v.url) {
                    ShareLink(item: url, message: Text("Seguí mi vuelo \(v.trayecto) en vivo:")) {
                        Label("Compartir el link", systemImage: "square.and.arrow.up")
                    }
                    .tint(Tema.cian)
                    Button { UIPasteboard.general.url = url } label: { Label("Copiar", systemImage: "doc.on.doc") }
                        .tint(.secondary)
                }
                Spacer()
                Button(role: .destructive) { terminar() } label: { Text("Dejar de compartir") }
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 8)
    }
}

private struct FilaSeguidor: View {
    let s: SeguidorTracker
    let texto: String
    let recien: Bool
    let ocupado: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: s.vinculado ? "person.fill.checkmark" : s.vencida ? "clock.badge.xmark" : "clock")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(s.vinculado ? Tema.ok : s.vencida ? Tema.mal : Tema.aviso)
                .frame(width: 32, height: 32)
                .background((s.vinculado ? Tema.ok : s.vencida ? Tema.mal : Tema.aviso).opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(s.rotulo).font(.body.weight(.semibold))
                Text([s.estado, s.vence].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                if let l = s.link, let url = URL(string: l) {
                    ShareLink(item: url, subject: Text("Seguí mis vuelos"), message: Text(texto)) {
                        Label("Mandar la invitación", systemImage: "square.and.arrow.up")
                            .font(.footnote.weight(.semibold))
                    }
                    .tint(recien ? Tema.cian : .secondary)
                    .buttonStyle(.borderless)
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            if ocupado { ProgressView() }
        }
        .padding(.vertical, 6)
    }
}

private extension String {
    var nilSiVacio: String? { isEmpty ? nil : self }
}
