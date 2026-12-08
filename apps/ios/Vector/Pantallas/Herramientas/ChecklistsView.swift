import SwiftUI

/// Las checklists del piloto: la lista, usarlas tildando y editarlas en texto. Funcionan sin señal con
/// la última copia guardada en el teléfono. **Vector no trae ninguna de fábrica.**
struct ChecklistsView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var paquete: PaqueteChecklists?
    @State private var aviones: [Avion] = []
    @State private var copia = false
    @State private var error: String?
    @State private var cargando = true
    @State private var nueva = false

    var body: some View {
        Group {
            if let paquete {
                if paquete.checklists.isEmpty { vacia } else { lista(paquete.checklists) }
            } else if cargando {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("No pudimos leer tus checklists", systemImage: "wifi.slash")
                } description: {
                    Text(error ?? "Revisá la señal y probá de nuevo.")
                } actions: {
                    Button("Reintentar") { Task { await cargar() } }.buttonStyle(.borderedProminent).tint(Tema.cian)
                }
            }
        }
        .background(Tema.noche)
        .navigationTitle("Checklists")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { nueva = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Nueva checklist")
                    .disabled(copia)
            }
        }
        .sheet(isPresented: $nueva) {
            NavigationStack { EditorChecklistView(checklist: nil, aviones: aviones) { await cargar() } }
        }
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    private func cargar() async {
        do {
            let (p, esCopia) = try await sesion.checklists()
            paquete = p
            copia = esCopia
            error = nil
        } catch {
            if paquete == nil { self.error = error.localizedDescription }
        }
        if let a = try? await sesion.aviones() { aviones = a.filter { $0.is_simulator != true } }
        cargando = false
    }

    private var vacia: some View {
        ContentUnavailableView {
            Label("Todavía no cargaste ninguna", systemImage: "checklist")
        } description: {
            Text("Escribí o pegá la de tu escuela o tu avión, tal cual está en tu papel. Vector no trae ninguna.")
        } actions: {
            Button("Crear una checklist") { nueva = true }.buttonStyle(.borderedProminent).tint(Tema.cian)
        }
    }

    private func lista(_ cs: [ChecklistApp]) -> some View {
        List {
            if copia {
                Label("Sin señal: mostrando la última copia guardada en el teléfono.", systemImage: "icloud.slash")
                    .font(.footnote).foregroundStyle(Tema.aviso)
                    .listRowBackground(Color.clear)
            }
            ForEach(cs) { c in
                NavigationLink {
                    ChecklistDetalleView(checklist: c, aviones: aviones, sinSenal: copia) { await cargar() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.nombre).font(.headline)
                        Text(subtitulo(c)).font(Tema.mono(12)).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 52, alignment: .leading)
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func subtitulo(_ c: ChecklistApp) -> String {
        let pasos = c.estructura.secciones.reduce(0) { $0 + $1.elementos.filter(\.esPaso).count }
        let matriculas = c.avionIds.compactMap { id in aviones.first { $0.id == id }?.registration }
        let quien: String
        if !matriculas.isEmpty { quien = matriculas.joined(separator: " · ") }
        else if c.avionIds.isEmpty { quien = "Sin avión" }
        else { quien = "\(c.avionIds.count) \(c.avionIds.count == 1 ? "avión" : "aviones")" }
        return "\(pasos) \(pasos == 1 ? "paso" : "pasos") · \(quien)"
    }
}

/// Una checklist: se usa (lo que importa) o se edita.
struct ChecklistDetalleView: View {
    let checklist: ChecklistApp
    let aviones: [Avion]
    let sinSenal: Bool
    let alCambiar: () async -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var editando = false

    var body: some View {
        UsarChecklistView(checklist: checklist)
            .background(Tema.noche)
            .navigationTitle(checklist.nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Editar") { editando = true }.disabled(sinSenal)
                }
            }
            .sheet(isPresented: $editando) {
                NavigationStack {
                    // Al guardar se vuelve a la lista, que ya trae la checklist nueva.
                    EditorChecklistView(checklist: checklist, aviones: aviones) {
                        await alCambiar()
                        cerrar()
                    } alBorrar: {
                        await alCambiar()
                        cerrar()
                    }
                }
            }
    }
}

/// Crear o editar una checklist en texto, con la vista previa que arma la web y los aviones que la usan.
struct EditorChecklistView: View {
    let checklist: ChecklistApp?
    let aviones: [Avion]
    let alGuardar: () async -> Void
    var alBorrar: (() async -> Void)? = nil

    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @Environment(\.horizontalSizeClass) private var ancho
    @State private var nombre = ""
    @State private var texto = ""
    @State private var asignados: Set<String> = []
    @State private var vista: VistaPreviaChecklist?
    @State private var guardando = false
    @State private var error: String?
    @State private var confirmarBorrado = false
    @State private var ayuda = false

    private static let formato = """
    # Antes del despegue
    - Frenos: PUESTOS
    - Mezcla: RICA
      - Sub-paso con sangría (A., B., C.)
    > Una nota, sin tilde
    """

    private var nombreVacio: Bool { nombre.trimmingCharacters(in: .whitespaces).isEmpty }
    private var puedeGuardar: Bool { !guardando && !nombreVacio && vista?.motivo == nil }

    var body: some View {
        Group {
            if ancho == .regular {
                HStack(alignment: .top, spacing: 0) {
                    formulario.frame(maxWidth: .infinity)
                    Divider()
                    vistaPrevia.frame(maxWidth: .infinity)
                }
            } else {
                formulario
            }
        }
        .background(Tema.noche)
        .navigationTitle(checklist == nil ? "Nueva checklist" : "Editar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                Button { Task { await guardar() } } label: {
                    if guardando { ProgressView() } else { Text("Guardar").bold() }
                }
                .disabled(!puedeGuardar)
            }
        }
        .confirmationDialog("¿Borrar «\(checklist?.nombre ?? "")»?", isPresented: $confirmarBorrado, titleVisibility: .visible) {
            Button("Borrar la checklist", role: .destructive) { Task { await borrar() } }
        } message: {
            Text("Los aviones que la tenían quedan sin checklist.")
        }
        .onAppear {
            guard nombre.isEmpty, texto.isEmpty else { return }
            nombre = checklist?.nombre ?? ""
            texto = checklist?.texto ?? ""
            asignados = Set(checklist?.avionIds ?? [])
        }
        .task(id: "\(nombre)\u{0}\(texto)") {
            // Con un respiro: la web parsea y valida lo escrito, sin una consulta por cada tecla.
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            if let v = try? await sesion.parsearChecklist(nombre: nombre, texto: texto) { vista = v }
        }
    }

    private var formulario: some View {
        Form {
            Section("Nombre") {
                TextField("Ej.: Antes del despegue", text: $nombre)
                    .textInputAutocapitalization(.sentences)
            }
            Section {
                TextEditor(text: $texto)
                    .font(Tema.mono(14))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 280)
                    .accessibilityLabel("Texto de la checklist")
                DisclosureGroup("Cómo se escribe", isExpanded: $ayuda) {
                    Text(Self.formato).font(Tema.mono(12)).foregroundStyle(.secondary).padding(.vertical, 4)
                    Text("`# Título` abre una sección. `- texto` es un paso; `Etiqueta: valor` separa la etiqueta del valor. Una línea con sangría que empieza con `- ` es un sub-paso. `> texto` es una nota. Lo que escribas antes del primer `#` es una introducción.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let m = vista?.motivo, !nombreVacio {
                    Label(m, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Tema.aviso)
                }
            } header: { Text("Texto") }

            Section {
                if aviones.isEmpty {
                    Text("No tenés aviones en el Hangar.").foregroundStyle(.secondary)
                }
                ForEach(aviones) { a in
                    Toggle(isOn: Binding(get: { asignados.contains(a.id) }, set: { on in
                        if on { asignados.insert(a.id) } else { asignados.remove(a.id) }
                    })) {
                        VStack(alignment: .leading) {
                            Text(a.registration).font(Tema.mono(15, .semibold))
                            Text(a.type ?? "").font(.footnote).foregroundStyle(.secondary)
                            if let otra = a.checklist_id, otra != checklist?.id, asignados.contains(a.id) {
                                Text("Reemplaza a la que tiene").font(.caption).foregroundStyle(Tema.aviso)
                            }
                        }
                    }
                    .tint(Tema.cian)
                }
            } header: { Text("Aviones con esta checklist") }

            if ancho != .regular, let v = vista, !nombreVacio || !texto.isEmpty {
                Section("Vista previa") { resumen(v) }
            }

            if let error { Section { Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(Tema.mal) } }

            if checklist != nil, alBorrar != nil {
                Section { Button("Borrar la checklist", role: .destructive) { confirmarBorrado = true } }
            }
        }
        .scrollContentBackground(.hidden)
    }

    /// iPad: la checklist como va a quedar, al lado de lo que se escribe (sin guardar tildes).
    @ViewBuilder private var vistaPrevia: some View {
        if let v = vista, !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            UsarChecklistView(
                checklist: ChecklistApp(id: checklist?.id ?? "nueva", nombre: nombre, texto: texto, actualizada: nil, estructura: v.estructura, avionIds: []),
                vistaPrevia: true
            )
        } else {
            ContentUnavailableView("Vista previa", systemImage: "checklist", description: Text("Acá se ve cómo queda a medida que escribís."))
        }
    }

    private func resumen(_ v: VistaPreviaChecklist) -> some View {
        let pasos = v.estructura.secciones.reduce(0) { $0 + $1.elementos.filter(\.esPaso).count }
        return VStack(alignment: .leading, spacing: 6) {
            Text("\(v.estructura.secciones.count) \(v.estructura.secciones.count == 1 ? "sección" : "secciones") · \(pasos) \(pasos == 1 ? "paso" : "pasos")")
                .font(Tema.mono(12)).foregroundStyle(.secondary)
            ForEach(Array(v.estructura.secciones.enumerated()), id: \.offset) { _, s in
                Text(s.titulo ?? "Introducción").font(.subheadline.weight(.semibold))
            }
        }
    }

    private func guardar() async {
        guardando = true
        error = nil
        defer { guardando = false }
        do {
            let id: String
            if let c = checklist {
                try await sesion.guardarChecklist(id: c.id, nombre: nombre, texto: texto)
                id = c.id
            } else {
                id = try await sesion.crearChecklist(nombre: nombre, texto: texto)
            }
            do { try await sesion.asignarChecklist(id: id, avionIds: Array(asignados)) } catch {
                self.error = "Se guardó la checklist, pero no los aviones: \(error.localizedDescription)"
                await alGuardar()
                return
            }
            await alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrar() async {
        guard let c = checklist else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.borrarChecklist(id: c.id)
            await alBorrar?()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
