import SwiftUI

/// Lo que una pantalla le pide a otra pestaña: abrir una ruta en el Mapa ("Abrir en el Mapa" desde un
/// plan, como `/dashboard/mapa?plan=` de la web).
@MainActor
final class Navegacion: ObservableObject {
    struct RutaParaMapa: Equatable { let ruta: String; let avionId: String?; let vez = UUID() }
    @Published var pestana: Int
    @Published var rutaParaMapa: RutaParaMapa?
    /// Cambia para rehacer la pila del Mapa: el plan se abre desde adentro del Mapa y tiene que volver a la raíz.
    @Published var reinicioMapa = 0
    init(pestana: Int) { self.pestana = pestana }

    func abrirEnElMapa(_ ruta: String, avionId: String?) {
        rutaParaMapa = RutaParaMapa(ruta: ruta, avionId: avionId)
        reinicioMapa += 1
        pestana = 4
    }
}

/// Los planes de vuelo (0.10): la lista de la web (`/dashboard/plan-de-vuelo`) con su estado, y el
/// plan nuevo con el editor nativo (`PlanEditorView`).
struct PlanesView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var planes: [PlanResumen]?
    @State private var error: String?
    @State private var aviones: [Avion] = []
    @State private var eligiendoAvion = false
    @State private var editor: PlanParaEditar?
    @State private var armando = false

    var body: some View {
        List {
            if let planes {
                if planes.isEmpty {
                    ContentUnavailableView("Sin planes de vuelo", systemImage: "doc.text",
                                           description: Text("Armá uno con el +: el avión del Hangar llena lo fijo y vos ponés la salida, la ruta y el destino."))
                        .listRowBackground(Color.clear)
                }
                ForEach(planes) { p in
                    NavigationLink { PlanView(id: p.id, titulo: p.tramo) } label: { FilaPlan(plan: p) }
                        .listRowBackground(Color.clear)
                }
            } else if let error {
                ContentUnavailableView("No se pudieron leer los planes", systemImage: "wifi.exclamationmark", description: Text(error))
                    .listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Planes de vuelo")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if armando { ProgressView() } else {
                    Button { eligiendoAvion = true } label: { Image(systemName: "plus") }.accessibilityLabel("Plan nuevo")
                }
            }
        }
        .confirmationDialog("¿Con qué avión?", isPresented: $eligiendoAvion, titleVisibility: .visible) {
            ForEach(aviones.filter { $0.is_simulator != true }) { a in
                Button([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")) { Task { await nuevo(a.id) } }
            }
            Button("Sin avión") { Task { await nuevo(nil) } }
        }
        .sheet(item: $editor) { p in
            NavigationStack { PlanEditorView(plan: p, alTerminar: { _ in Task { await cargar() } }) }
        }
        .alert("No se pudo", isPresented: Binding(get: { error != nil && planes != nil }, set: { if !$0 { error = nil } })) {
            Button("Entendido", role: .cancel) {}
        } message: { Text(error ?? "") }
        .refreshable { await cargar() }
        // Al volver de un plan (duplicado, mandado, registrado), la lista al día.
        .onAppear { if planes != nil { Task { await cargar() } } }
        .task {
            await cargar()
            aviones = (try? await sesion.aviones()) ?? []
        }
    }

    private func nuevo(_ avionId: String?) async {
        armando = true
        defer { armando = false }
        do {
            let (f, oficinas) = try await sesion.formularioPlan(avionId: avionId)
            editor = PlanParaEditar(id: UUID().uuidString.lowercased(), nuevo: true, formulario: f, oficinas: oficinas)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func cargar() async {
        do { planes = try await sesion.planes(); error = nil } catch { self.error = error.localizedDescription }
    }
}

private struct FilaPlan: View {
    let plan: PlanResumen
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.tramo).font(Tema.numero(18))
                Text([plan.salidaArgentina, plan.matricula].compactMap { $0 }.joined(separator: " · "))
                    .font(Tema.mono(12)).foregroundStyle(.secondary)
            }
            Spacer()
            EstadoPlanChip(estado: plan.estado, respuesta: plan.respuesta)
        }
        .padding(.vertical, 6)
    }
}

/// El estado con el color de la web: listo en cian, presentado en verde (o lo que contestó la oficina).
struct EstadoPlanChip: View {
    let estado: String
    var respuesta: String? = nil
    var body: some View {
        let (texto, color): (String, Color) = switch (estado, respuesta) {
        case ("presentado", "rechazado"): ("Rechazado", Tema.mal)
        case ("presentado", "corregir"): ("A corregir", Tema.aviso)
        case ("presentado", "aceptado"): ("Aceptado", Tema.ok)
        case ("presentado", _): ("Presentado", Tema.ok)
        case ("listo", _): ("Listo", Tema.cian)
        case ("volado", _): ("Volado", .secondary)
        case ("cancelado", _): ("Cancelado", .secondary)
        case ("descartado", _): ("No se voló", .secondary)
        default: ("Borrador", Tema.aviso)
        }
        Text(texto.uppercased())
            .font(Tema.mono(10, .semibold)).tracking(1)
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .overlay(Capsule().stroke(color.opacity(0.5), lineWidth: 0.5))
    }
}

/// Un plan: lo que dice, lo que le falta, el FPL, el PDF y lo que se hace con él ante la oficina ARO.
/// Mandar, demorar y cancelar los hace el servidor con lo guardado, como en la web.
struct PlanView: View {
    let id: String
    let titulo: String
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var navegacion: Navegacion
    @State private var plan: PlanDetalle?
    @State private var error: String?
    @State private var trabajando = false
    @State private var pdf: URL?
    @State private var confirmar: AccionPlan?
    @State private var pidiendoDemora = false
    @State private var horaDemora = ""
    @State private var registrando = false
    @State private var hecho: String?
    @State private var falla: String?
    @State private var editor: PlanParaEditar?

    var body: some View {
        ScrollView {
            if let p = plan {
                VStack(alignment: .leading, spacing: 0) {
                    encabezado(p)
                    if p.preguntarSiVolo { yaVolaste(p) }
                    if !p.errores.isEmpty || !p.avisos.isEmpty { problemas(p) }
                    datos(p)
                    if let fpl = p.fpl { mensaje(fpl) }
                    acciones(p)
                    if !p.envios.isEmpty || !p.respuestas.isEmpty { oficina(p) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            } else if let error {
                ContentUnavailableView("No se pudo leer el plan", systemImage: "doc.questionmark", description: Text(error))
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        .background(Tema.noche)
        .navigationTitle(titulo)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await cargar() }
        .task { await cargar() }
        .sheet(item: Binding(get: { pdf.map(ArchivoPDF.init) }, set: { if $0 == nil { pdf = nil } })) { a in
            NavigationStack {
                VistaPDF(url: a.url).ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Plan de vuelo").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { pdf = nil } }
                        ToolbarItem(placement: .primaryAction) { ShareLink(item: a.url) }
                    }
            }
        }
        .sheet(item: $editor) { p in
            NavigationStack { PlanEditorView(plan: p, alTerminar: { _ in Task { await cargar() } }) }
        }
        .sheet(isPresented: $registrando) {
            if let p = plan { NavigationStack { RegistrarVueloView(modo: .nuevo(p.prellenado)) } }
        }
        .onChange(of: registrando) { if !registrando { Task { await cargar() } } }
        .confirmationDialog(textoConfirmar, isPresented: Binding(get: { confirmar != nil }, set: { if !$0 { confirmar = nil } }), titleVisibility: .visible) {
            if let a = confirmar {
                Button(a == .mandar ? "Mandar a la oficina" : a == .cancelar ? "Cancelar el plan" : "No lo volé", role: a == .mandar ? nil : .destructive) {
                    Task { await hacer(a) }
                }
            }
        }
        .alert("No se pudo", isPresented: Binding(get: { falla != nil }, set: { if !$0 { falla = nil } })) {
            Button("Entendido", role: .cancel) {}
        } message: { Text(falla ?? "") }
        .alert("Demora (DLA)", isPresented: $pidiendoDemora) {
            TextField("Hora nueva en UTC, 1830", text: $horaDemora).keyboardType(.numberPad)
            Button("Mandar") { Task { await hacer(.demora, hora: horaDemora) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("La salida nueva, en UTC, como en el formulario. Se manda a la oficina del plan.")
        }
    }

    private var textoConfirmar: String {
        switch confirmar {
        case .mandar: "El plan va por mail a la oficina ARO con el PDF firmado, con copia a vos."
        case .cancelar: "Se manda la cancelación (CNL) a la oficina. Un plan cancelado no manda nada más."
        case .noLoVole: "El plan deja de preguntar si volaste."
        default: ""
        }
    }

    // MARK: - Bloques

    private func encabezado(_ p: PlanDetalle) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Rotulo("Plan de vuelo")
                Spacer()
                EstadoPlanChip(estado: p.estado, respuesta: p.respuesta)
            }
            Text("\(p.salida ?? "····") → \(p.destino ?? "····")").font(Tema.display(34))
            if let a = p.salidaArgentina {
                HStack(spacing: 10) {
                    Text(a).font(Tema.numero(17))
                    if let u = p.salidaUtc { Text(u).font(Tema.mono(13)).foregroundStyle(.secondary) }
                }
            }
            if let m = p.matricula { Text(m).font(Tema.mono(13)).foregroundStyle(.secondary) }
            if p.demoras > 0 { Text("Con \(p.demoras) demora\(p.demoras == 1 ? "" : "s"): la hora es la vigente.").font(.footnote).foregroundStyle(.secondary) }
            if let hecho { Label(hecho, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Tema.ok) }
        }
        .padding(.vertical, 16)
    }

    private func yaVolaste(_ p: PlanDetalle) -> some View {
        Tarjeta(titulo: "¿Ya volaste?") {
            Text("Ya pasó la llegada estimada. Registralo con el avión, la ruta y la fecha del plan; los horarios los ponés vos.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button { registrando = true } label: { Text("Registrar el vuelo").bold() }
                    .buttonStyle(.borderedProminent).tint(Tema.cian).foregroundStyle(Tema.noche)
                Button("No lo volé") { confirmar = .noLoVole }.buttonStyle(.bordered)
            }
        }
    }

    private func problemas(_ p: PlanDetalle) -> some View {
        Tarjeta(titulo: p.completo ? "Avisos" : "Le falta · \(p.porcentaje) %") {
            ForEach(p.errores, id: \.self) { e in
                Label { Text("**\(e.campo)** · \(e.mensaje)") } icon: { Image(systemName: "xmark.circle.fill").foregroundStyle(Tema.mal) }
                    .font(.subheadline)
            }
            ForEach(p.avisos, id: \.self) { e in
                Label { Text("**\(e.campo)** · \(e.mensaje)") } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tema.aviso) }
                    .font(.subheadline)
            }
            if !p.completo && editable(p) {
                Button { Task { await editar() } } label: { Label("Completarlo", systemImage: "pencil") }.font(.subheadline)
            }
        }
    }

    private func datos(_ p: PlanDetalle) -> some View {
        Tarjeta(titulo: "El plan") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                fila("Ruta", p.ruta.isEmpty ? "—" : p.ruta)
                fila("Nivel", p.nivel)
                fila("Velocidad", p.velocidad)
                fila("EET", p.eet)
                fila("Autonomía", p.autonomia)
                fila("Personas", p.personas)
            }
        }
    }

    private func fila(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k.uppercased()).font(Tema.mono(11, .semibold)).tracking(1).foregroundStyle(.secondary)
            Text(v.isEmpty ? "—" : v).font(Tema.mono(15)).textSelection(.enabled)
        }
    }

    private func mensaje(_ fpl: String) -> some View {
        Tarjeta(titulo: "Mensaje FPL") {
            Text(fpl).font(Tema.mono(13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Button { UIPasteboard.general.string = fpl; hecho = "FPL copiado" } label: { Label("Copiar", systemImage: "doc.on.doc") }
                .font(.subheadline)
        }
    }

    private func acciones(_ p: PlanDetalle) -> some View {
        Tarjeta(titulo: "Acciones") {
            VStack(alignment: .leading, spacing: 16) {
                if p.puedeMandar {
                    Button { confirmar = .mandar } label: { Label("Mandar a la oficina", systemImage: "paperplane.fill").bold() }
                        .buttonStyle(.borderedProminent).tint(Tema.cian).foregroundStyle(Tema.noche)
                }
                if p.completo {
                    Button { Task { await abrirPdf(p) } } label: { Label("Ver el PDF", systemImage: "doc.richtext") }
                }
                if !p.mapa.ruta.isEmpty {
                    Button { navegacion.abrirEnElMapa(p.mapa.ruta, avionId: p.mapa.aircraftId) } label: { Label("Abrir en el Mapa", systemImage: "map") }
                    if !p.mapa.salteados.isEmpty {
                        Text("En el Mapa no van: \(p.mapa.salteados.joined(separator: ", ")).").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if p.puedeDemorar {
                    Button { horaDemora = ""; pidiendoDemora = true } label: { Label("Mandar una demora", systemImage: "clock.arrow.circlepath") }
                }
                if p.puedeCancelar {
                    Button(role: .destructive) { confirmar = .cancelar } label: { Label("Cancelar el plan", systemImage: "xmark.octagon") }
                }
                if !p.preguntarSiVolo, p.estado == "presentado" || p.estado == "listo" {
                    Button { registrando = true } label: { Label("Registrar el vuelo", systemImage: "square.and.pencil") }
                }
                if editable(p) {
                    Button { Task { await editar() } } label: { Label("Editar el plan", systemImage: "pencil") }
                }
                Button { Task { await duplicar() } } label: { Label("Duplicar para otro vuelo", systemImage: "plus.square.on.square") }
            }
            .disabled(trabajando)
            .overlay { if trabajando { ProgressView() } }
        }
    }

    private func oficina(_ p: PlanDetalle) -> some View {
        Tarjeta(titulo: "La oficina") {
            ForEach(p.envios, id: \.self) { e in
                HStack(alignment: .firstTextBaseline) {
                    Text(e.tipo).font(Tema.mono(12, .semibold)).foregroundStyle(Tema.cian)
                    Text(e.a).font(.subheadline).lineLimit(1)
                    Spacer()
                    Text(e.hora).font(Tema.mono(12)).foregroundStyle(.secondary)
                }
            }
            ForEach(p.respuestas, id: \.self) { r in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        EstadoPlanChip(estado: "presentado", respuesta: r.clasificacion)
                        Spacer()
                        Text(r.hora).font(Tema.mono(12)).foregroundStyle(.secondary)
                    }
                    Text(r.texto).font(.subheadline).foregroundStyle(.secondary).lineLimit(6)
                }
            }
        }
    }

    // MARK: -

    /// Un plan presentado se cambia con una modificación (CHG) ante la oficina, no editándolo.
    private func editable(_ p: PlanDetalle) -> Bool { p.estado == "borrador" || p.estado == "listo" }

    private func editar() async {
        trabajando = true
        defer { trabajando = false }
        do {
            let (r, f, oficinas) = try await sesion.planParaEditar(id)
            editor = PlanParaEditar(id: id, nuevo: false, formulario: f, oficinas: oficinas, revision: r)
        } catch { mostrar(error) }
    }

    private func duplicar() async {
        trabajando = true
        defer { trabajando = false }
        do {
            let (f, oficinas) = try await sesion.formularioPlan(duplicarDe: id)
            editor = PlanParaEditar(id: UUID().uuidString.lowercased(), nuevo: true, formulario: f, oficinas: oficinas)
        } catch { mostrar(error) }
    }

    private func cargar() async {
        do { plan = try await sesion.plan(id); error = nil } catch { self.error = error.localizedDescription }
    }

    private func abrirPdf(_ p: PlanDetalle) async {
        trabajando = true
        defer { trabajando = false }
        do { pdf = try await sesion.pdfPlan(p) } catch { mostrar(error) }
    }

    private func hacer(_ a: AccionPlan, hora: String? = nil) async {
        trabajando = true
        defer { trabajando = false }
        do {
            try await sesion.accionPlan(id, a, hora: hora)
            hecho = switch a {
            case .mandar: "Mandado a la oficina"
            case .demora: "Demora mandada"
            case .cancelar: "Cancelación mandada"
            case .noLoVole: "Anotado: no se voló"
            }
            await cargar()
            // Mandado el plan, la respuesta de la oficina llega como aviso: es el momento de pedir el permiso.
            if a == .mandar { await AvisosPush.shared.pedirSiHaceFalta() }
        } catch {
            mostrar(error)
        }
    }

    private func mostrar(_ e: Error) { falla = e.localizedDescription; hecho = nil }
}

private struct ArchivoPDF: Identifiable { let url: URL; var id: String { url.path } }
