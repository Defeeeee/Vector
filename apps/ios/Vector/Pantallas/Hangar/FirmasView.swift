import PencilKit
import SwiftUI

/// Firmas del libro y el libro en PDF (Fase 5 del plan 12): lo de `/dashboard/history/firmas` —tu
/// firma, quienes certifican con sus sellos y las constancias del frente— **ya armado por la web**
/// (`/api/app/firmas`), y el PDF que arma la web (`/api/bitacora/libro-anac`).
///
/// La foto de una firma la limpia la web con el mismo código del navegador (`CapturaDeFirma`).
/// **Vector nunca dibuja un sello a partir de datos**: cada imagen es una foto o un trazo del piloto.
/// El dorso de cada hoja y asignar personas a los vuelos siguen en la web.
struct FirmasView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var firmas: FirmasDelLibro?
    @State private var error: String?
    @State private var hoja: Hoja?
    @State private var falla: String?
    @State private var trabajando = false
    @State private var borrar: Borrar?
    // El PDF
    @State private var libroId: String?
    @State private var conFirma = false
    @State private var conCertificaciones = false
    @State private var conDorsos = false
    @State private var armando = false
    @State private var pdf: URL?

    enum Hoja: Identifiable {
        case titular
        case persona(FirmasDelLibro.Persona?)
        case constancia
        var id: String {
            switch self {
            case .titular: "titular"
            case .persona(let p): "persona-\(p?.id ?? "nueva")"
            case .constancia: "constancia"
            }
        }
    }

    struct Borrar: Identifiable {
        let id: String
        let accion: String
        let titulo: String
    }

    var body: some View {
        ScrollView {
            if let f = firmas {
                if f.alumno {
                    ContentUnavailableView("Como alumno piloto no llevás libro de vuelo", systemImage: "book.closed",
                                           description: Text("Tus vuelos alimentan el camino a la PPA. Cuando la rindas, cargá la fecha en el Hangar y vas a tener tu libro."))
                        .padding(.top, 60)
                } else {
                    contenido(f)
                }
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos leer tus firmas", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Reintentar") { Task { await cargar() } }.buttonStyle(.borderedProminent)
                }
                .padding(.top, 80)
            } else {
                ProgressView().controlSize(.large).padding(.top, 120)
            }
        }
        .background(Tema.noche)
        .navigationTitle("Firmas del libro")
        .refreshable { await cargar() }
        .task { if firmas == nil { await cargar() } }
        .sheet(item: $hoja) { h in
            NavigationStack { hojaDe(h) }
        }
        .sheet(item: Binding(get: { pdf.map(ArchivoDelLibro.init) }, set: { if $0 == nil { pdf = nil } })) { a in
            NavigationStack {
                VistaPDF(url: a.url).ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Libro de vuelo").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { pdf = nil } }
                        ToolbarItem(placement: .primaryAction) { ShareLink(item: a.url) }
                    }
            }
        }
        .confirmationDialog(borrar?.titulo ?? "", isPresented: Binding(get: { borrar != nil }, set: { if !$0 { borrar = nil } }), titleVisibility: .visible) {
            if let b = borrar {
                Button("Quitar", role: .destructive) { Task { await hacer(b.accion, ["id": b.id]) } }
            }
        }
        .alert("No se pudo", isPresented: Binding(get: { falla != nil }, set: { if !$0 { falla = nil } })) {
            Button("Entendido", role: .cancel) {}
        } message: { Text(falla ?? "") }
    }

    private func cargar() async {
        do {
            let f = try await sesion.firmasDelLibro()
            withAnimation(.snappy) { firmas = f }
            if libroId == nil { libroId = f.libros.first(where: \.principal)?.id ?? f.libros.first?.id }
            error = nil
        } catch {
            if firmas == nil { self.error = error.localizedDescription }
        }
    }

    private func hacer(_ accion: String, _ datos: [String: Any?]) async {
        trabajando = true
        defer { trabajando = false }
        do {
            try await sesion.accionFirmas(accion, datos)
            await cargar()
        } catch {
            falla = error.localizedDescription
        }
    }

    @ViewBuilder
    private func hojaDe(_ h: Hoja) -> some View {
        let listo = { Task { await cargar() } }
        switch h {
        case .titular: TuFirmaEditor(alGuardar: { listo() })
        case .persona(let p): PersonaEditor(persona: p, cargos: firmas?.cargos ?? [], alGuardar: { listo() })
        case .constancia: ConstanciaEditor(vuelos: firmas?.vuelos ?? [], alGuardar: { listo() })
        }
    }

    @ViewBuilder
    private func contenido(_ f: FirmasDelLibro) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            libroPdf(f)
            Tarjeta(titulo: "Tu firma") {
                Text("La de titular del libro: va al pie de cada hoja con «Con mi firma de titular». Es la misma que firma tus planes de vuelo.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let t = f.titular {
                    PapelDeFirma(png: t, alto: 90).frame(maxWidth: 320)
                } else {
                    Text("Todavía no la guardaste.").font(.subheadline)
                }
                BotonDeBloque(titulo: f.titular == nil ? "Dibujar mi firma" : "Cambiarla", icono: "signature") { hoja = .titular }
            }
            personas(f)
            constancias(f)
            Tarjeta(titulo: "Dorso de cada hoja") {
                Text("Lo que va atrás de cada hoja (las fotos, los sellos y los textos que agregues) se arma en la web. Sin cargar nada, el dorso suma solo el sello de quien certificó cada vuelo.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Link(destination: Config.web.appending(path: "dashboard/history/firmas")) {
                    Label("Abrir Firmas del libro en la web", systemImage: "arrow.up.right")
                }
                .tint(Tema.cian)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .disabled(trabajando)
    }

    // MARK: - El PDF

    private func libroPdf(_ f: FirmasDelLibro) -> some View {
        Tarjeta(titulo: "Libro de vuelo en PDF") {
            Text("La hoja del libro de siempre, para imprimir. El PDF no es «oficial»: cada vuelo se declara en el CAD.")
                .font(.subheadline).foregroundStyle(.secondary)
            if f.libros.count > 1 {
                Picker("Libro", selection: $libroId) {
                    ForEach(f.libros) { l in Text(l.nombre).tag(Optional(l.id)) }
                }
                .tint(Tema.cian)
            }
            VStack(alignment: .leading, spacing: 12) {
                opcion("Con mi firma de titular", "«Tu firma» en cada hoja.", $conFirma)
                opcion("Con las firmas de los certificantes", "En la celda de cada vuelo, y las constancias en el frente de su hoja. Un vuelo sin certificante queda en blanco.", $conCertificaciones)
                opcion("Con el dorso de cada hoja", "Una página después de cada hoja, para imprimir a doble faz.", $conDorsos)
            }
            .tint(Tema.cian)
            Button {
                Task { await armarPdf(f) }
            } label: {
                HStack {
                    if armando { ProgressView().tint(Tema.noche) }
                    Text(armando ? "Armando el libro…" : "Armar el PDF").bold()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Tema.cian)
            .foregroundStyle(Tema.noche)
            .disabled(armando)
        }
    }

    private func opcion(_ titulo: String, _ detalle: String, _ valor: Binding<Bool>) -> some View {
        Toggle(isOn: valor) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.subheadline.weight(.semibold))
                Text(detalle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func armarPdf(_ f: FirmasDelLibro) async {
        armando = true
        defer { armando = false }
        let nombre = f.libros.count > 1 ? (f.libros.first { $0.id == libroId }?.nombre ?? "Libro de vuelo") : "Libro de vuelo"
        do {
            pdf = try await sesion.libroEnPdf(libroId: f.libros.count > 1 ? libroId : nil, firma: conFirma,
                                              certificaciones: conCertificaciones, dorsos: conDorsos, nombre: nombre)
        } catch {
            falla = error.localizedDescription
        }
    }

    // MARK: - Quienes certifican

    private func personas(_ f: FirmasDelLibro) -> some View {
        Tarjeta(titulo: "Quienes certifican") {
            Text("Tus instructores y quien certifica tus vuelos: su firma (el trazo solo, para la celda «Certificaciones») y sus sellos (la firma con sello, para el dorso).")
                .font(.subheadline).foregroundStyle(.secondary)
            if f.personas.isEmpty {
                Text("Todavía no cargaste a nadie.").font(.subheadline)
            }
            ForEach(f.personas) { p in
                Button { hoja = .persona(p) } label: { FilaPersona(persona: p) }.buttonStyle(.plain)
            }
            BotonDeBloque(titulo: "Agregar una persona", icono: "person.badge.plus") { hoja = .persona(nil) }
            if f.vuelosParaAsociar > 0 || f.sinCertificante > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    if f.vuelosParaAsociar > 0 {
                        Text("\(f.vuelosParaAsociar == 1 ? "1 vuelo dice" : "\(Formato.entero(f.vuelosParaAsociar)) vuelos dicen") el nombre de una persona guardada y no están asociados.")
                    }
                    if f.sinCertificante > 0 {
                        Text("\(f.sinCertificante == 1 ? "1 vuelo no tiene" : "\(Formato.entero(f.sinCertificante)) vuelos no tienen") quien lo certifique.")
                    }
                    Link(destination: Config.web.appending(path: "dashboard/history/firmas")) {
                        Label("Asignarlos en la web", systemImage: "arrow.up.right")
                    }
                    .tint(Tema.cian)
                }
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.top, 6)
            }
        }
    }

    // MARK: - Constancias

    private func constancias(_ f: FirmasDelLibro) -> some View {
        Tarjeta(titulo: "Constancias en el frente") {
            Text("La foto del sello que una autoridad estampó en el frente de la hoja, como el de ANAC en tu examen. Tiene que ser la foto del sello real: Vector no dibuja sellos.")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(f.constancias) { c in
                HStack(spacing: 12) {
                    PapelDeFirma(png: c.png, alto: 52).frame(width: 104)
                    Text(c.vuelo).font(Tema.mono(12)).lineLimit(2)
                    Spacer()
                    Button(role: .destructive) {
                        borrar = Borrar(id: c.id, accion: "constancia-borrar", titulo: "¿Quitar la constancia de \(c.vuelo)?")
                    } label: { Image(systemName: "trash") }
                    .tint(Tema.mal)
                    .accessibilityLabel("Quitar la constancia")
                }
            }
            if f.vuelos.isEmpty {
                Text("Cuando tengas vuelos cargados, vas a poder sumarles constancias.").font(.footnote).foregroundStyle(.secondary)
            } else {
                BotonDeBloque(titulo: "Agregar una constancia", icono: "plus") { hoja = .constancia }
            }
        }
    }
}

private struct ArchivoDelLibro: Identifiable { let url: URL; var id: String { url.path } }

private struct FilaPersona: View {
    let persona: FirmasDelLibro.Persona
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PapelDeFirma(png: persona.png, alto: 52).frame(width: 104)
            VStack(alignment: .leading, spacing: 3) {
                Text(persona.nombre).font(.body.weight(.semibold)).lineLimit(1)
                Text([persona.licencia, persona.cargo?.capitalized(with: Locale(identifier: "es_AR"))].compactMap { $0 }.joined(separator: " · ").ifEmpty("Sin licencia ni cargo"))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                Text(resumen).font(Tema.mono(11)).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 18)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
    private var resumen: String {
        var p = [persona.vuelos == 1 ? "1 vuelo" : "\(Formato.entero(persona.vuelos)) vuelos"]
        p.append(persona.sellos.count == 1 ? "1 sello" : "\(persona.sellos.count) sellos")
        if !persona.automatica { p.append("firma a mano") }
        return p.joined(separator: " · ").uppercased()
    }
}

// MARK: - Tu firma

/// Dibujar tu firma con el dedo o el lápiz, como en el editor del plan de la web (`FirmaPiloto`).
private struct TuFirmaEditor: View {
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var lienzo = PKCanvasView()
    @State private var guardando = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Firmá en el recuadro con el dedo o el lápiz. Queda guardada para tu libro y tus planes de vuelo.")
                .font(.subheadline).foregroundStyle(.secondary)
            DibujoDeFirma(lienzo: lienzo)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Button("Borrar y volver a firmar") { lienzo.drawing = PKDrawing() }.tint(Tema.cian)
            if let error { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal).font(.footnote) }
            Spacer()
        }
        .padding(20)
        .background(Tema.noche)
        .navigationTitle("Tu firma")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else { Button("Guardar") { Task { await guardar() } }.bold() }
            }
        }
    }

    private func guardar() async {
        guard let png = DibujoDeFirma.png(de: lienzo) else { error = "Firmá en el recuadro antes de guardar."; return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionFirmas("titular", ["png": png])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Una persona

/// Alta o ficha de quien certifica (`Personas.tsx`): su firma (el trazo solo), sus datos, si su firma
/// va sola en sus vuelos, y sus sellos (la firma con sello, uno por cargo). La firma de otro se usa
/// sólo con su autorización y la pantalla lo pide.
private struct PersonaEditor: View {
    let persona: FirmasDelLibro.Persona?
    let cargos: [FirmasDelLibro.Cargo]
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var nombre = ""
    @State private var licencia = ""
    @State private var cargo: Int?
    @State private var automatica = true
    @State private var png: String?
    @State private var cambiarFirma = false
    @State private var autorizado = false
    @State private var sellos: [FirmasDelLibro.Sello] = []
    @State private var nuevoSello = false
    @State private var guardando = false
    @State private var borrar = false
    @State private var quitarSello: FirmasDelLibro.Sello?
    @State private var error: String?

    private var nueva: Bool { persona == nil }
    private var puedeGuardar: Bool {
        !nombre.trimmingCharacters(in: .whitespaces).isEmpty && (nueva ? (png != nil && autorizado) : (!cambiarFirma || png != nil))
    }

    var body: some View {
        Form {
            Section {
                if let p = persona, !cambiarFirma {
                    PapelDeFirma(png: p.png, alto: 90)
                    Button("Cambiar su firma") { cambiarFirma = true }.tint(Tema.cian)
                } else {
                    CapturaDeFirma(modo: "firma", png: $png)
                }
            } header: {
                Text("Su firma, el trazo solo")
            } footer: {
                Text("Va en la celda «Certificaciones» de sus vuelos.")
            }
            Section("Datos") {
                TextField("Aclaración (Juan Pérez)", text: $nombre).textInputAutocapitalization(.characters)
                TextField("Licencia (opcional)", text: $licencia).textInputAutocapitalization(.characters)
                Picker("Cargo en el CAD", selection: $cargo) {
                    Text("Sin elegir").tag(Int?.none)
                    ForEach(cargos) { c in Text(c.nombre.capitalized(with: Locale(identifier: "es_AR"))).tag(Optional(c.id)) }
                }
                if !nueva {
                    Toggle("Su firma va sola en sus vuelos", isOn: $automatica)
                }
            }
            if nueva {
                Section {
                    Toggle(isOn: $autorizado) {
                        Text("Confirmo que esta persona me autorizó a guardar su firma.").font(.subheadline)
                    }
                } footer: {
                    Text("Usá la firma de alguien sólo con su autorización: certificar es suyo. Si firma con sello, sumáselo después en su ficha.")
                }
            } else {
                Section {
                    ForEach(sellos) { s in
                        HStack(spacing: 12) {
                            PapelDeFirma(png: s.png, alto: 56).frame(width: 112)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.etiqueta).font(.subheadline.weight(.semibold))
                                if let c = s.cargo { Text(c.capitalized(with: Locale(identifier: "es_AR"))).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Button(role: .destructive) { quitarSello = s } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).tint(Tema.mal)
                                .accessibilityLabel("Quitar el sello \(s.etiqueta)")
                        }
                    }
                    Button { nuevoSello = true } label: { Label("Agregar un sello", systemImage: "plus") }.tint(Tema.cian)
                } header: {
                    Text("Sus sellos")
                } footer: {
                    Text("La firma con sello, uno por cargo: van al dorso de las hojas con sus vuelos.")
                }
                if let p = persona, p.vuelos > 0 || !p.alias.isEmpty {
                    Section("En tus vuelos") {
                        LabeledContent("Vuelos que certificó", value: Formato.entero(p.vuelos))
                        if !p.alias.isEmpty { LabeledContent("También aparece como", value: p.alias.joined(separator: ", ")) }
                    }
                }
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
            if !nueva {
                Section {
                    Button("Borrar a esta persona", role: .destructive) { borrar = true }
                } footer: {
                    Text("Sus vuelos quedan sin quien los certifique.")
                }
            }
        }
        .environment(\.locale, Locale(identifier: "es_AR"))
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(persona?.nombre ?? "Nueva persona")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else { Button("Guardar") { Task { await guardar() } }.bold().disabled(!puedeGuardar) }
            }
        }
        .sheet(isPresented: $nuevoSello) {
            if let p = persona {
                NavigationStack {
                    SelloEditor(persona: p, cargos: cargos, cargoSugerido: cargo) { s in
                        sellos = s
                        alGuardar()
                    }
                }
            }
        }
        .confirmationDialog("¿Borrar a \(persona?.nombre ?? "")?", isPresented: $borrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { Task { await borrarPersona() } }
        }
        .confirmationDialog("¿Quitar el sello «\(quitarSello?.etiqueta ?? "")»?", isPresented: Binding(get: { quitarSello != nil }, set: { if !$0 { quitarSello = nil } }), titleVisibility: .visible) {
            Button("Quitar", role: .destructive) { if let s = quitarSello { Task { await sacarSello(s) } } }
        } message: {
            Text("Sus vuelos siguen con esta persona, sin sello.")
        }
        .onAppear {
            guard let p = persona else { return }
            nombre = p.nombre
            licencia = p.licencia ?? ""
            cargo = p.autoridadId
            automatica = p.automatica
            sellos = p.sellos
        }
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        do {
            if let p = persona {
                try await sesion.accionFirmas("persona-editar", [
                    "id": p.id, "nombre": nombre, "licencia": licencia, "autoridadId": cargo.map { $0 as Any } ?? NSNull(),
                    "automatica": automatica, "png": cambiarFirma ? png : nil,
                ])
            } else {
                try await sesion.accionFirmas("persona", [
                    "nombre": nombre, "licencia": licencia, "autoridadId": cargo, "png": png, "autorizado": autorizado,
                ])
            }
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrarPersona() async {
        guard let p = persona else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionFirmas("persona-borrar", ["id": p.id])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sacarSello(_ s: FirmasDelLibro.Sello) async {
        do {
            try await sesion.accionFirmas("sello-borrar", ["id": s.id])
            sellos.removeAll { $0.id == s.id }
            alGuardar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Un sello más de una persona: la foto de su firma con sello (conserva colores), una etiqueta y su cargo.
private struct SelloEditor: View {
    let persona: FirmasDelLibro.Persona
    let cargos: [FirmasDelLibro.Cargo]
    let cargoSugerido: Int?
    let alGuardar: ([FirmasDelLibro.Sello]) -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var png: String?
    @State private var etiqueta = ""
    @State private var cargo: Int?
    @State private var guardando = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                CapturaDeFirma(modo: "dorso", png: $png)
            } header: {
                Text("Su firma con sello")
            }
            Section("Datos") {
                TextField("Etiqueta (Jefe de instructores)", text: $etiqueta)
                Picker("Cargo en el CAD", selection: $cargo) {
                    Text("Sin elegir").tag(Int?.none)
                    ForEach(cargos) { c in Text(c.nombre.capitalized(with: Locale(identifier: "es_AR"))).tag(Optional(c.id)) }
                }
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Sello de \(persona.nombre)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else {
                    Button("Guardar") { Task { await guardar() } }.bold()
                        .disabled(png == nil || etiqueta.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onAppear { cargo = cargoSugerido }
    }

    private func guardar() async {
        guard let png else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionFirmas("sello", ["personaId": persona.id, "etiqueta": etiqueta, "autoridadId": cargo, "png": png])
            // La ficha muestra los sellos que vuelven del servidor, con su id.
            let sellos = try await sesion.firmasDelLibro().personas.first { $0.id == persona.id }?.sellos ?? []
            alGuardar(sellos)
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Una constancia

/// La foto del sello real de una autoridad para el frente de la hoja de un vuelo (`Constancias.tsx`).
private struct ConstanciaEditor: View {
    let vuelos: [FirmasDelLibro.VueloElegible]
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var vueloId = ""
    @State private var png: String?
    @State private var guardando = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Picker("Vuelo", selection: $vueloId) {
                    ForEach(vuelos) { v in Text(v.texto).tag(v.id) }
                }
                .pickerStyle(.navigationLink)
            } footer: {
                Text("Los exámenes primero; después, los más nuevos.")
            }
            Section {
                CapturaDeFirma(modo: "dorso", png: $png)
            } header: {
                Text("La foto del sello")
            } footer: {
                Text("Tiene que ser la foto del sello real: Vector no dibuja sellos. Va sobre las columnas de discriminación, desde el renglón de ese vuelo.")
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Constancia")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else {
                    Button("Guardar") { Task { await guardar() } }.bold().disabled(png == nil || vueloId.isEmpty)
                }
            }
        }
        .onAppear { if vueloId.isEmpty { vueloId = vuelos.first?.id ?? "" } }
    }

    private func guardar() async {
        guard let png else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionFirmas("constancia", ["vueloId": vueloId, "png": png])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
