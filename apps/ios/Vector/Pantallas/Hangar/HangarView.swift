import SwiftUI

/// El Hangar (Fase 5 del plan 12): lo de `/dashboard/settings` de la web —tu perfil y el CMA, tus
/// aviones, tu libro (o tus horas de antes, si sos alumno) y tus packs— **ya armado por la web**
/// (`/api/app/hangar`). Cerrar sesión está en «Más». Lo que sigue sólo en la web (los vencimientos,
/// tu @, los avisos, bajar tus datos) se abre allá.
struct HangarView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var hangar: Hangar?
    @State private var error: String?
    @State private var editor: Editor?

    /// Qué se está editando, en una hoja.
    enum Editor: Identifiable {
        case perfil
        case avion(AvionDelHangar?)
        case libro(LibroDelHangar?)
        case horasAlumno
        case pack(PackDeHoras?)
        var id: String {
            switch self {
            case .perfil: "perfil"
            case .avion(let a): "avion-\(a?.id ?? "nuevo")"
            case .libro(let l): "libro-\(l?.id ?? "nuevo")"
            case .horasAlumno: "horas"
            case .pack(let p): "pack-\(p?.id ?? "nuevo")"
            }
        }
    }

    var body: some View {
        ScrollView {
            if let h = hangar {
                contenido(h)
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos leer tu Hangar", systemImage: "wifi.exclamationmark")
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
        .navigationTitle("Hangar")
        .refreshable { await cargar() }
        .task { if hangar == nil { await cargar() } }
        .sheet(item: $editor) { e in
            NavigationStack { hoja(e) }
        }
    }

    private func cargar() async {
        do {
            let h = try await sesion.hangar()
            withAnimation(.snappy) { hangar = h }
            error = nil
        } catch {
            if hangar == nil { self.error = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func hoja(_ e: Editor) -> some View {
        let alGuardar = { Task { await cargar() } }
        if let h = hangar {
            switch e {
            case .perfil: PerfilEditor(hangar: h, alGuardar: { alGuardar() })
            case .avion(let a): AvionEditor(avion: a, categorias: h.categorias, alGuardar: { alGuardar() })
            case .libro(let l): LibroEditor(libro: l, sePuedeBorrar: (h.libros?.count ?? 0) > 1, alGuardar: { alGuardar() })
            case .horasAlumno: HorasAlumnoEditor(inicial: h.horasDeAntes ?? HorasDeAntesAlumno(), alGuardar: { alGuardar() })
            case .pack(let p): PackEditor(pack: p, aviones: h.aviones.filter { !$0.simulador }, alGuardar: { alGuardar() })
            }
        }
    }

    @ViewBuilder
    private func contenido(_ h: Hangar) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !h.incompletos.isEmpty {
                BandaAviso(texto: "Completá los datos de \(Self.enumerar(h.incompletos)): los agregamos desde tu libro con matrícula y modelo.")
                    .padding(.bottom, 8)
            }
            perfil(h)
            if let libros = h.libros { librosBloque(libros) }
            if h.alumno, let horas = h.horasDeAntes { horasAlumno(horas) }
            aviones(h)
            packs(h)
            Tarjeta(titulo: "En la web") {
                Text("Los vencimientos, tu @ y lo que publicás, los avisos y descargar todos tus datos siguen en vectoraero.ar.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Link(destination: Config.web.appending(path: "dashboard/settings")) {
                    Label("Abrir el Hangar en la web", systemImage: "arrow.up.right")
                }
                .tint(Tema.cian)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    static func enumerar(_ l: [String]) -> String {
        guard l.count > 1 else { return l.first ?? "" }
        return l.dropLast().joined(separator: ", ") + " y " + (l.last ?? "")
    }

    // MARK: - Perfil

    private func perfil(_ h: Hangar) -> some View {
        Tarjeta(titulo: "Perfil del piloto") {
            VStack(alignment: .leading, spacing: 4) {
                Text([h.perfil.nombre, h.perfil.apellido].filter { !$0.isEmpty }.joined(separator: " ").ifEmpty("Piloto sin nombre"))
                    .font(Tema.display(26))
                Text(h.alumno ? "Alumno piloto" : "Licencia \(h.perfil.licencia.ifEmpty("—"))")
                    .font(Tema.mono(13)).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                if !h.alumno {
                    dato("Nº de licencia", h.perfil.licenciaNumero ?? "—")
                    dato("Legajo (ANAC)", h.perfil.legajo ?? "—")
                }
                if !h.perfil.fechaPpaTexto.isEmpty { dato("Rendiste la PPA", h.perfil.fechaPpaTexto) }
                HStack(alignment: .firstTextBaseline) {
                    Text("CMA vence").foregroundStyle(.secondary)
                    Spacer()
                    if let c = h.cma {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(c.venceTexto).font(Tema.mono(15, .semibold))
                            Label(c.detalle, systemImage: Tema.icono(c.tono)).font(.caption).foregroundStyle(Tema.color(c.tono))
                        }
                    } else {
                        Text("Sin cargar").font(Tema.mono(15)).foregroundStyle(.secondary)
                    }
                }
            }
            .font(.subheadline)
            BotonDeBloque(titulo: "Editar el perfil", icono: "pencil") { editor = .perfil }
        }
    }

    private func dato(_ titulo: String, _ valor: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titulo).foregroundStyle(.secondary)
            Spacer()
            Text(valor).font(Tema.mono(15))
        }
    }

    // MARK: - Libros

    private func librosBloque(_ libros: [LibroDelHangar]) -> some View {
        Tarjeta(titulo: libros.count > 1 ? "Libros de vuelo" : "Tu libro de vuelo") {
            if libros.isEmpty {
                Text("Todavía no tenés libro. Crealo para cargar las horas que traés del de papel.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(libros) { l in
                Button { editor = .libro(l) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "book.closed.fill").foregroundStyle(Tema.cian).frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(l.nombre).font(.body.weight(.semibold))
                                if libros.count > 1 && l.principal {
                                    Text("POR DEFECTO").font(Tema.mono(9, .semibold)).foregroundStyle(.secondary)
                                }
                            }
                            Text(detalleLibro(l)).font(Tema.mono(12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            // Con un solo libro no se ofrece agregar (3.13.0, como la web); sin ninguno, sí.
            if libros.count != 1 {
                BotonDeBloque(titulo: libros.isEmpty ? "Crear tu libro" : "Agregar un libro", icono: "plus") { editor = .libro(nil) }
            }
            Text("Las firmas y los sellos del PDF están en «Firmas y libro en PDF».")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func detalleLibro(_ l: LibroDelHangar) -> String {
        var partes: [String] = []
        if let v = l.vuelos { partes.append(v == 1 ? "1 vuelo" : "\(Formato.entero(v)) vuelos") }
        if l.totalApertura > 0 { partes.append("\(Formato.horas(l.totalApertura)) h de antes") }
        if l.renglones != 15 { partes.append("\(l.renglones) renglones por hoja") }
        return partes.isEmpty ? "Tocá para cargar tus horas de antes" : partes.joined(separator: " · ")
    }

    // MARK: - Horas de antes del alumno

    private func horasAlumno(_ a: HorasDeAntesAlumno) -> some View {
        Tarjeta(titulo: "Tus horas de antes") {
            Text("Lo que volaste antes de usar Vector. Se suma a tus vuelos en el camino a la PPA, cada parte en su requisito.")
                .font(.subheadline).foregroundStyle(.secondary)
            VStack(spacing: 8) {
                dato("Doble mando", "\(Formato.horas(a.doble_mando)) h")
                dato("De esas, de noche", "\(Formato.horas(a.instruccion_nocturna)) h")
                dato("Aterrizajes nocturnos", Formato.entero(a.aterrizajes_nocturnos))
                dato("Vuelo solo, de día", "\(Formato.horas(a.solo)) h")
                dato("De esas, de travesía", "\(Formato.horas(a.solo_travesia)) h")
                dato("Travesía de 150 NM", a.travesia_larga ? "Hecha" : "Todavía no")
            }
            .font(.subheadline)
            BotonDeBloque(titulo: "Corregir", icono: "pencil") { editor = .horasAlumno }
        }
    }

    // MARK: - Aviones

    private func aviones(_ h: Hangar) -> some View {
        Tarjeta(titulo: "Mis aeronaves") {
            if h.aviones.isEmpty {
                Text("No hay aeronaves registradas aún.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(h.aviones) { a in
                Button { editor = .avion(a) } label: { FilaAvion(avion: a) }.buttonStyle(.plain)
            }
            BotonDeBloque(titulo: "Agregar una aeronave", icono: "plus") { editor = .avion(nil) }
        }
    }

    // MARK: - Packs

    private func packs(_ h: Hangar) -> some View {
        Tarjeta(titulo: "Packs de horas") {
            if h.packs.isEmpty {
                Text("No hay packs de horas registrados aún.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(h.packs) { p in
                Button { editor = .pack(p) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(p.nombre).font(.body.weight(.semibold)).lineLimit(1)
                                Text(p.activo ? "ACTIVO" : "INACTIVO").font(Tema.mono(9, .semibold))
                                    .foregroundStyle(p.activo ? Tema.ok : .secondary)
                            }
                            Text([p.matriculas.ifEmpty("Sin aeronaves"), p.inicioTexto.isEmpty ? nil : "desde el \(p.inicioTexto)"].compactMap { $0 }.joined(separator: " · "))
                                .font(Tema.mono(12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(Formato.horas(p.restan)).font(Tema.numero(20)).foregroundStyle(p.restan < 0 ? Tema.mal : .primary)
                            Text("/ \(Formato.horas(p.total, decimales: 0)) h").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            BotonDeBloque(titulo: "Agregar un pack", icono: "plus") { editor = .pack(nil) }
        }
    }
}

private struct FilaAvion: View {
    let avion: AvionDelHangar
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: avion.simulador ? "desktopcomputer" : "airplane")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(avion.simulador ? .purple : Tema.cian)
                .frame(width: 36, height: 36)
                .background((avion.simulador ? Color.purple : Tema.cian).opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(avion.matricula).font(Tema.mono(16, .semibold))
                    if avion.incompleto {
                        Text("COMPLETAR").font(Tema.mono(9, .semibold)).foregroundStyle(Tema.aviso)
                    }
                }
                Text(detalle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var detalle: String {
        var p: [String] = [avion.modelo.ifEmpty(avion.icao)]
        if let t = avion.tas { p.append("\(Formato.entero(Int(t.rounded()))) kt") }
        if let c = avion.consumo { p.append("\(Formato.horas(c)) L/h") }
        if let k = avion.checklist { p.append(k) }
        return p.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension String {
    func ifEmpty(_ otro: String) -> String { isEmpty ? otro : self }
}

// MARK: - Editores

/// El perfil (`ProfileForm`): nombre, licencia y, si no es alumno, el número y el legajo que van en
/// el encabezado del libro en PDF. La fecha de la PPA aparece al dejar de ser alumno. El CMA se
/// guarda como el del alta (`upsertCmaDocument`).
private struct PerfilEditor: View {
    let hangar: Hangar
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var nombre = ""
    @State private var apellido = ""
    @State private var licencia = ""
    @State private var numero = ""
    @State private var legajo = ""
    @State private var fechaPpa = Date()
    @State private var conCma = false
    @State private var cma = Date()
    @State private var guardando = false
    @State private var error: String?

    /// `esAlumno` de `lib/licencias.ts`: la licencia contiene "ALUMNO". Sólo para mostrar u ocultar
    /// campos mientras se escribe; quien decide qué se guarda es la web.
    private var alumno: Bool { licencia.uppercased().contains("ALUMNO") }
    private var pideFecha: Bool { hangar.perfil.pideFechaPpa && !alumno }

    var body: some View {
        Form {
            Section("Piloto") {
                TextField("Nombre", text: $nombre).textContentType(.givenName)
                TextField("Apellido", text: $apellido).textContentType(.familyName)
            }
            Section {
                Picker("Licencia", selection: $licencia) {
                    ForEach(hangar.opcionesLicencia, id: \.valor) { o in Text(o.etiqueta).tag(o.valor) }
                    if !licencia.isEmpty && !hangar.opcionesLicencia.contains(where: { $0.valor == licencia }) {
                        Text(licencia).tag(licencia)
                    }
                }
                if pideFecha {
                    DatePicker("Rendiste la PPA", selection: $fechaPpa, displayedComponents: .date)
                }
                if !alumno {
                    TextField("Nº de licencia (opcional)", text: $numero).textInputAutocapitalization(.characters)
                    TextField("Legajo ANAC (opcional)", text: $legajo).textInputAutocapitalization(.characters)
                }
            } header: {
                Text("Licencia (ANAC)")
            } footer: {
                if pideFecha {
                    Text("Los vuelos de antes de la PPA quedan como de alumno: no cuentan para la PCA ni van al libro de vuelo.")
                } else if !alumno {
                    Text("El número y el legajo van en el encabezado del libro de vuelo en PDF.")
                }
            }
            Section {
                Toggle("Tengo el CMA cargado", isOn: $conCma.animation())
                if conCma { DatePicker("Vence", selection: $cma, displayedComponents: .date) }
            } header: {
                Text("Certificado médico")
            } footer: {
                Text("Los demás vencimientos se cargan en la web.")
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
        }
        .environment(\.locale, Locale(identifier: "es_AR"))
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Perfil del piloto")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else { Button("Guardar") { Task { await guardar() } }.bold() }
            }
        }
        .onAppear {
            let p = hangar.perfil
            nombre = p.nombre
            apellido = p.apellido
            licencia = p.licencia.uppercased()
            numero = p.licenciaNumero ?? ""
            legajo = p.legajo ?? ""
            fechaPpa = FechaDelLibro.fecha(p.fechaPpa) ?? Date()
            if let c = hangar.cma, let d = FechaDelLibro.fecha(c.vence) { conCma = true; cma = d }
        }
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        // El CMA se manda sólo si cambió: `upsertCmaDocument` pisa la regla del documento.
        let cmaNuevo = conCma ? FechaDelLibro.iso(cma) : nil
        do {
            try await sesion.accionHangar("perfil", [
                "nombre": nombre, "apellido": apellido, "licencia": licencia,
                "licenciaNumero": numero, "legajo": legajo,
                "fechaPpa": pideFecha ? FechaDelLibro.iso(fechaPpa) : nil,
                "cmaVence": cmaNuevo != hangar.cma?.vence ? cmaNuevo : nil,
            ])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Un avión (`AircraftForm` y la edición de `AircraftCard`). Se manda todo lo que tiene: la web
/// pisa cada campo con lo que llega.
private struct AvionEditor: View {
    let avion: AvionDelHangar?
    let categorias: [Hangar.Opcion]
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var matricula = ""
    @State private var modelo = ""
    @State private var icao = ""
    @State private var categoria = "MONT-T"
    @State private var simulador = false
    @State private var tas: Double?
    @State private var consumo: Double?
    @State private var tanque: Double?
    @State private var potencia: Double?
    @State private var guardando = false
    @State private var borrar = false
    @State private var error: String?

    var body: some View {
        Form {
            if avion?.incompleto == true {
                Section {
                    Label("Lo agregamos desde tu libro con matrícula y modelo: faltan el tipo OACI y la categoría.", systemImage: "exclamationmark.circle")
                        .font(.subheadline).foregroundStyle(Tema.aviso)
                }
            }
            Section("Aeronave") {
                TextField("Matrícula (LV-ABC)", text: $matricula).textInputAutocapitalization(.characters).autocorrectionDisabled().font(Tema.mono(17))
                TextField("Marca y modelo", text: $modelo)
                TextField("Tipo OACI (C152)", text: $icao).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Picker("Categoría (ANAC)", selection: $categoria) {
                    ForEach(categorias, id: \.valor) { c in Text(c.etiqueta).tag(c.valor) }
                    if !categorias.contains(where: { $0.valor == categoria }) { Text(categoria.ifEmpty("Sin elegir")).tag(categoria) }
                }
                CampoNumeroHangar(titulo: "Potencia", valor: $potencia, unidad: "HP", entero: true)
            }
            Section {
                Toggle("Es un simulador", isOn: $simulador)
            } footer: {
                Text("Las sesiones de simulador se anotan en el libro pero no suman horas de vuelo.")
            }
            Section {
                CampoNumeroHangar(titulo: "TAS de crucero", valor: $tas, unidad: "kt", entero: true)
                CampoNumeroHangar(titulo: "Consumo", valor: $consumo, unidad: "L/h")
                CampoNumeroHangar(titulo: "Tanque utilizable", valor: $tanque, unidad: "L")
            } header: {
                Text("Performance")
            } footer: {
                Text("Para el tiempo y el combustible de la ruta en el Mapa y el plan de vuelo. Sin cargar, Vector no inventa un número.")
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
            if avion != nil {
                Section {
                    Button("Borrar la aeronave", role: .destructive) { borrar = true }
                }
            }
        }
        .environment(\.locale, Locale(identifier: "es_AR"))
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(avion?.matricula ?? "Aeronave nueva")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else {
                    Button("Guardar") { Task { await guardar() } }.bold().disabled(matricula.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .confirmationDialog("¿Borrar \(avion?.matricula ?? "la aeronave")?", isPresented: $borrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { Task { await borrarAvion() } }
        } message: {
            Text("No se puede borrar si tiene vuelos cargados.")
        }
        .onAppear {
            guard let a = avion else { return }
            matricula = a.matricula
            modelo = a.modelo
            icao = a.icao
            categoria = a.categoria.isEmpty ? "MONT-T" : a.categoria
            simulador = a.simulador
            tas = a.tas
            consumo = a.consumo
            tanque = a.tanque
            potencia = a.potencia
        }
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionHangar("avion", [
                "id": avion?.id, "matricula": matricula, "modelo": modelo, "icao": icao, "categoria": categoria,
                "simulador": simulador, "tas": tas, "consumo": consumo, "tanque": tanque, "potencia": potencia,
            ])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrarAvion() async {
        guard let a = avion else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionHangar("avion-borrar", ["id": a.id])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Un libro (`LogbooksManager`): el nombre, los renglones por hoja y las horas que trae del de papel,
/// copiadas casillero por casillero de la fila de totales (`OpeningBalanceFields`).
private struct LibroEditor: View {
    let libro: LibroDelHangar?
    let sePuedeBorrar: Bool
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var nombre = "Mi libro"
    @State private var descripcion = ""
    @State private var renglones: Double? = 15
    @State private var a = AperturaLibro()
    @State private var guardando = false
    @State private var borrar = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Libro") {
                TextField("Nombre", text: $nombre)
                TextField("Descripción (opcional)", text: $descripcion)
                CampoNumeroHangar(titulo: "Renglones por hoja", valor: $renglones, entero: true)
            }
            Section {
                CampoHoras(titulo: "Piloto · día", valor: $a.pic_day_loc)
                CampoHoras(titulo: "Piloto · noche", valor: $a.pic_night_loc)
                CampoHoras(titulo: "Copiloto · día", valor: $a.sic_day_loc)
                CampoHoras(titulo: "Copiloto · noche", valor: $a.sic_night_loc)
            } header: {
                Text("Tus horas de antes · sobre aeródromo")
            } footer: {
                Text("Copialas de la fila «Totales» de la última hoja de tu libro de papel.")
            }
            Section("Travesía") {
                CampoHoras(titulo: "Piloto · día", valor: $a.pic_day_tra)
                CampoHoras(titulo: "Piloto · noche", valor: $a.pic_night_tra)
                CampoHoras(titulo: "Copiloto · día", valor: $a.sic_day_tra)
                CampoHoras(titulo: "Copiloto · noche", valor: $a.sic_night_tra)
            }
            Section {
                CampoHoras(titulo: "Aterrizajes", valor: $a.landings, entero: true)
                CampoHoras(titulo: "Instrumentos piloto", valor: $a.imc_pil)
                CampoHoras(titulo: "Instrumentos copiloto", valor: $a.imc_cop)
                CampoHoras(titulo: "Capota", valor: $a.capota)
            } header: {
                Text("Discriminación")
            } footer: {
                Text("Instrumentos y capota ya están adentro de los tiempos de vuelo: no se suman al total.")
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
            if libro != nil && sePuedeBorrar {
                Section { Button("Borrar el libro", role: .destructive) { borrar = true } }
            }
        }
        .environment(\.locale, Locale(identifier: "es_AR"))
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(libro == nil ? "Libro nuevo" : "Editar el libro")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else { Button("Guardar") { Task { await guardar() } }.bold() }
            }
        }
        .confirmationDialog("¿Borrar «\(libro?.nombre ?? "")»?", isPresented: $borrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { Task { await borrarLibro() } }
        } message: {
            Text("No se puede borrar un libro que todavía tiene vuelos.")
        }
        .onAppear {
            guard let l = libro else { return }
            nombre = l.nombre
            descripcion = l.descripcion ?? ""
            renglones = Double(l.renglones)
            a = l.apertura
        }
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        do {
            let apertura = try JSONSerialization.jsonObject(with: JSONEncoder().encode(a))
            try await sesion.accionHangar("libro", [
                "id": libro?.id, "nombre": nombre, "descripcion": descripcion,
                "renglones": renglones.map { Int($0) }, "apertura": apertura,
            ])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrarLibro() async {
        guard let l = libro else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionHangar("libro-borrar", ["id": l.id])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Las horas de antes del alumno (`AperturaAlumnoFields`), con el desglose de la RAAC 61.520(a).
/// La web las revisa (`revisarAperturaPPA`): las partes no pueden superar al todo.
private struct HorasAlumnoEditor: View {
    let inicial: HorasDeAntesAlumno
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var a = HorasDeAntesAlumno()
    @State private var guardando = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Con instructor") {
                CampoHoras(titulo: "Doble mando", valor: $a.doble_mando)
                CampoHoras(titulo: "De esas, de noche", valor: $a.instruccion_nocturna)
                CampoHoras(titulo: "Aterrizajes nocturnos", valor: Binding(get: { Double(a.aterrizajes_nocturnos) }, set: { a.aterrizajes_nocturnos = Int($0) }), entero: true)
            }
            Section("Solo") {
                CampoHoras(titulo: "Vuelo solo, de día", valor: $a.solo)
                CampoHoras(titulo: "De esas, de travesía", valor: $a.solo_travesia)
                Toggle("Ya hice la travesía de 150 NM con dos aterrizajes", isOn: $a.travesia_larga)
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
        }
        .environment(\.locale, Locale(identifier: "es_AR"))
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Tus horas de antes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else { Button("Guardar") { Task { await guardar() } }.bold() }
            }
        }
        .onAppear { a = inicial }
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionHangar("horas-alumno", ["apertura": try JSONSerialization.jsonObject(with: JSONEncoder().encode(a))])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Un pack de horas (`FlightPackForm` y `FlightPackCard`): las horas que compraste y en qué aviones
/// se descuentan. Lo que queda lo calcula el backend con cada vuelo.
private struct PackEditor: View {
    let pack: PackDeHoras?
    let aviones: [AvionDelHangar]
    let alGuardar: () -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var nombre = ""
    @State private var total: Double?
    @State private var elegidos: Set<String> = []
    @State private var inicio = Date()
    @State private var activo = true
    @State private var guardando = false
    @State private var borrar = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Pack") {
                TextField("Nombre (Pack 10 h · Aeroclub)", text: $nombre)
                CampoNumeroHangar(titulo: "Horas", valor: $total, unidad: "h")
                DatePicker("Desde", selection: $inicio, displayedComponents: .date)
                if pack != nil { Toggle("Activo", isOn: $activo) }
            }
            Section {
                if aviones.isEmpty { Text("Primero agregá una aeronave.").foregroundStyle(.secondary) }
                ForEach(aviones) { a in
                    Button {
                        if elegidos.contains(a.id) { elegidos.remove(a.id) } else { elegidos.insert(a.id) }
                    } label: {
                        HStack {
                            Text(a.matricula).font(Tema.mono(16))
                            Text(a.modelo).foregroundStyle(.secondary)
                            Spacer()
                            if elegidos.contains(a.id) { Image(systemName: "checkmark").foregroundStyle(Tema.cian) }
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Se descuenta al volar")
            }
            if let p = pack {
                Section { LabeledContent("Quedan", value: "\(Formato.horas(p.restan)) de \(Formato.horas(p.total)) h") }
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
            if pack != nil {
                Section { Button("Borrar el pack", role: .destructive) { borrar = true } }
            }
        }
        .environment(\.locale, Locale(identifier: "es_AR"))
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(pack == nil ? "Pack nuevo" : "Editar el pack")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else {
                    Button("Guardar") { Task { await guardar() } }.bold().disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty || (total ?? 0) <= 0)
                }
            }
        }
        .confirmationDialog("¿Borrar el pack «\(pack?.nombre ?? "")»?", isPresented: $borrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { Task { await borrarPack() } }
        }
        .onAppear {
            guard let p = pack else { return }
            nombre = p.nombre
            total = p.total
            elegidos = Set(p.avionIds)
            inicio = FechaDelLibro.fecha(p.inicio) ?? Date()
            activo = p.activo
        }
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionHangar("pack", [
                "id": pack?.id, "nombre": nombre, "total": total, "avionIds": Array(elegidos),
                "inicio": FechaDelLibro.iso(inicio), "activo": activo,
            ])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrarPack() async {
        guard let p = pack else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.accionHangar("pack-borrar", ["id": p.id])
            alGuardar()
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
