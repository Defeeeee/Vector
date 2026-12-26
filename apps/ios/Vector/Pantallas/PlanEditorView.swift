import SwiftUI

/// Lo que abre el editor: el plan (con su id, que pone el teléfono si es nuevo) y con qué arranca.
struct PlanParaEditar: Identifiable {
    let id: String
    let nuevo: Bool
    var formulario: FormularioCrudo
    var oficinas: [OficinaParaElegir]
    /// La revisión con que se abrió (un plan guardado): se ve lo que falta antes del primer cambio.
    var revision: PlanDetalle? = nil
}

/// El editor del plan de vuelo, nativo (0.10; Federico: «por qué el FPL es web, no me gusta»). Las
/// casillas del formulario de EANA que se tocan en cada vuelo; lo fijo del avión (equipo, la 18 fija,
/// supervivencia, ELT, color) lo pone el perfil del Hangar al elegirlo, como en la web.
///
/// **La revisión no se repite en Swift:** cada cambio se guarda (un segundo después de dejar de
/// escribir, como el editor de la web) y el servidor contesta con lo que falta según la ENR 1.10.
struct PlanEditorView: View {
    @State var plan: PlanParaEditar
    var alTerminar: (String) -> Void = { _ in }
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar

    @State private var aviones: [Avion] = []
    @State private var revision: PlanDetalle?
    @State private var cambios = 0
    @State private var guardando = false
    @State private var creado = false
    @State private var error: String?
    @State private var aplicandoAvion = false

    private var f: [String: Any] { plan.formulario.valores }

    var body: some View {
        Form {
            resumenRevision

            Section("Avión") {
                Picker("Aeronave", selection: avionElegido) {
                    Text("Sin elegir").tag(String?.none)
                    ForEach(aviones.filter { $0.is_simulator != true }) { a in
                        Text([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")).tag(Optional(a.id))
                    }
                }
                .disabled(aplicandoAvion)
                campo("Matrícula", "matricula", "LV-ABC")
                campo("Tipo (OACI)", "tipoAeronave", "C152")
            }

            Section {
                campo("Aeródromo", aerodromo("salida"), "SADF")
                DatePicker("Fecha (UTC)", selection: fechaUtc, displayedComponents: .date)
                    .environment(\.timeZone, TimeZone(identifier: "UTC")!)
                campo("Hora (UTC)", "eobtUtc", "1830", teclado: .numberPad)
            } header: {
                Text("Salida")
            } footer: {
                if let a = revision?.salidaArgentina { Text("En hora argentina: \(a).") } else { Text("La hora va en UTC, como en el formulario.") }
            }

            Section("Destino") {
                campo("Aeródromo", aerodromo("destino"), "SADL")
                campo("EET", "eet", "0045", teclado: .numberPad)
                sugerida("eet")
                campo("Alternativa", aerodromo("altn1"), "")
                campo("2ª alternativa", aerodromo("altn2"), "")
            }

            Section("Ruta") {
                campo("Velocidad", "velocidad", "N0095")
                campo("Nivel", "nivel", "VFR")
                TextField("DCT", text: texto("ruta"), axis: .vertical)
                    .font(Tema.mono(15))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .lineLimit(2...6)
            }

            Section("A bordo") {
                campo("Autonomía", "autonomia", "0300", teclado: .numberPad)
                sugerida("autonomia")
                campo("Personas", "personas", "2", teclado: .numberPad)
                campo("Comandante", "piloto", "", mayusculas: false)
            }

            Section("Reglas y tipo") {
                Picker("Reglas", selection: texto("reglas")) {
                    Text("V · VFR").tag("V"); Text("Y · IFR, luego VFR").tag("Y"); Text("Z · VFR, luego IFR").tag("Z"); Text("I · IFR").tag("I")
                }
                Picker("Tipo de vuelo", selection: texto("tipoVuelo")) {
                    Text("G · General").tag("G"); Text("N · No regular").tag("N"); Text("S · Regular").tag("S"); Text("M · Militar").tag("M"); Text("X · Otro").tag("X")
                }
            }

            Section {
                TextField("RMK/", text: otro("RMK"), axis: .vertical).textInputAutocapitalization(.characters)
                TextField("Observaciones (N/)", text: texto("observaciones", mayusculas: false), axis: .vertical)
                campo("Color y marcas", "colorMarcas", "BLANCO Y ROJO")
            } header: {
                Text("Otros datos")
            } footer: {
                Text("DEP/, DEST/, ALTN/ y DOF/ los arma Vector. El equipo y la 18 fija vienen del avión.")
            }

            Section("Oficina ARO") {
                Picker("Oficina", selection: texto("oficina")) {
                    Text("Sin elegir").tag("")
                    ForEach(plan.oficinas, id: \.self) { o in
                        Text("\(o.nombre) · \(o.oaci)\(o.cerca ? " · cerca" : "")").tag(o.oaci)
                    }
                }
            }

            revisionSeccion

            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
        }
        .environment(\.locale, Locale(identifier: "es_AR"))
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(plan.nuevo && !creado ? "Plan nuevo" : "Editar el plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if guardando { ProgressView() } else if revision != nil { Image(systemName: "checkmark.icloud").foregroundStyle(.secondary) }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Listo") { Task { await terminar() } }.bold().disabled(guardando)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }.bold()
            }
        }
        .task {
            if revision == nil { revision = plan.revision }
            aviones = (try? await sesion.aviones()) ?? []
        }
        .task(id: cambios) {
            guard cambios > 0 else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await guardar()
        }
    }

    // MARK: - Revisión

    /// Arriba, una línea: completo, o cuánto falta. El detalle va al final, para no empujar las casillas.
    @ViewBuilder private var resumenRevision: some View {
        if let r = revision {
            Section {
                if r.completo {
                    Label(r.avisos.isEmpty ? "Completo, listo para mandar" : "Completo · \(r.avisos.count) aviso\(r.avisos.count == 1 ? "" : "s") al final",
                          systemImage: "checkmark.seal.fill").foregroundStyle(Tema.ok)
                } else {
                    Label("Le falta: \(r.errores.count) casilla\(r.errores.count == 1 ? "" : "s") · \(r.porcentaje) %", systemImage: "list.bullet.clipboard")
                        .foregroundStyle(Tema.aviso)
                }
            }
        } else if plan.nuevo && !creado {
            Section { Text("Se guarda solo mientras escribís; vas a ver lo que le falta.").font(.subheadline).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var revisionSeccion: some View {
        if let r = revision, !r.errores.isEmpty || !r.avisos.isEmpty {
            Section {
                ForEach(r.errores, id: \.self) { e in
                    Label { Text("**\(e.campo)** · \(e.mensaje)") } icon: { Image(systemName: "xmark.circle.fill").foregroundStyle(Tema.mal) }.font(.subheadline)
                }
                ForEach(r.avisos, id: \.self) { e in
                    Label { Text("**\(e.campo)** · \(e.mensaje)") } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tema.aviso) }.font(.subheadline)
                }
            } header: {
                Text(r.completo ? "Avisos" : "Lo que falta")
            }
        }
    }

    // MARK: - Campos

    private func campo(_ titulo: String, _ clave: String, _ ejemplo: String, teclado: UIKeyboardType = .default, mayusculas: Bool = true) -> some View {
        campo(titulo, texto(clave, mayusculas: mayusculas), ejemplo, teclado: teclado, mayusculas: mayusculas)
    }

    private func campo(_ titulo: String, _ valor: Binding<String>, _ ejemplo: String, teclado: UIKeyboardType = .default, mayusculas: Bool = true) -> some View {
        HStack {
            Text(titulo)
            Spacer()
            CampoLocal(valor: valor, ejemplo: ejemplo, teclado: teclado, mayusculas: mayusculas)
        }
    }

    /// La sugerencia del planificador, que se aplica con un toque (Federico, 2026-10-19: sugerir, no llenar).
    @ViewBuilder private func sugerida(_ k: String) -> some View {
        if let s = (f["sugerencias"] as? [String: Any])?[k] as? [String: Any], let v = s["valor"] as? String, v != f[k] as? String ?? "" {
            Button { cambiar(k, v) } label: {
                HStack {
                    Text(s["motivo"] as? String ?? "Sugerida").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Text("Usar \(v)").font(Tema.mono(15, .semibold)).foregroundStyle(Tema.cian)
                }
            }
        }
    }

    private func cambiar(_ k: String, _ v: Any) {
        plan.formulario.valores[k] = v
        cambios += 1
    }

    private func texto(_ k: String, mayusculas: Bool = true) -> Binding<String> {
        Binding(get: { f[k] as? String ?? "" }, set: { cambiar(k, mayusculas ? $0.uppercased() : $0) })
    }

    /// Un aeródromo se escribe como código; el nombre y las coordenadas los pone el servidor al guardar.
    private func aerodromo(_ k: String) -> Binding<String> {
        Binding(
            get: { (f[k] as? [String: Any])?["codigo"] as? String ?? "" },
            set: { v in
                let c = v.uppercased().trimmingCharacters(in: .whitespaces)
                cambiar(k, c.isEmpty ? NSNull() as Any : ["codigo": c, "nombre": ""] as [String: Any])
                // Como en la web, cambiar la salida vuelve a proponer la oficina.
                if k == "salida" { plan.formulario.valores["oficina"] = "" }
            })
    }

    private func otro(_ indicador: String) -> Binding<String> {
        Binding(
            get: { (f["otros"] as? [String: Any])?[indicador] as? String ?? "" },
            set: { v in
                var otros = f["otros"] as? [String: Any] ?? [:]
                otros[indicador] = v.uppercased().isEmpty ? nil : v.uppercased()
                cambiar("otros", otros)
            })
    }

    /// Lo que pone el perfil del avión (`aplicarAvion` de la web).
    private static let delAvion = ["aircraftId", "matricula", "tipoAeronave", "estela", "equipo", "vigilancia", "otros", "velocidad", "colorMarcas", "radio", "observaciones", "piloto", "origen"]

    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    private var fechaUtc: Binding<Date> {
        Binding(
            get: {
                let p = (f["dofUtc"] as? String ?? "").split(separator: "-").compactMap { Int($0) }
                guard p.count == 3 else { return .now }
                return Self.utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? .now
            },
            set: { d in
                let c = Self.utc.dateComponents([.year, .month, .day], from: d)
                cambiar("dofUtc", String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1))
            })
    }

    private var avionElegido: Binding<String?> {
        Binding(get: { f["aircraftId"] as? String }, set: { id in
            guard let id else { cambiar("aircraftId", NSNull()); return }
            Task { await aplicarAvion(id) }
        })
    }

    // MARK: - Servidor

    private func aplicarAvion(_ id: String) async {
        aplicandoAvion = true
        defer { aplicandoAvion = false }
        do {
            let antes = cambios
            let (nuevo, oficinas) = try await sesion.formularioPlan(base: plan.formulario, avionId: id)
            if cambios == antes {
                plan.formulario = nuevo
            } else {
                // Se siguió escribiendo mientras volvía: entra sólo lo del avión, sin pisar lo demás.
                for k in Self.delAvion { if let v = nuevo.valores[k] { plan.formulario.valores[k] = v } }
            }
            if !oficinas.isEmpty { plan.oficinas = oficinas }
            cambios += 1
        } catch {
            self.error = error.localizedDescription
        }
    }

    @discardableResult
    private func guardar() async -> Bool {
        guardando = true
        defer { guardando = false }
        do {
            let (r, servidor, oficinas) = try await sesion.guardarPlan(plan.id, plan.formulario, nuevo: plan.nuevo && !creado)
            creado = true
            revision = r
            error = nil
            plan.oficinas = oficinas
            // Lo que completó el servidor sin pisar lo que se siga escribiendo: la oficina propuesta.
            if (f["oficina"] as? String ?? "").isEmpty, let o = servidor.valores["oficina"] as? String { plan.formulario.valores["oficina"] = o }
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func terminar() async {
        if cambios > 0 || (plan.nuevo && !creado) {
            guard await guardar() else { return }
        }
        alTerminar(plan.id)
        cerrar()
    }
}

/// El texto vive en la casilla mientras se escribe y sube al formulario en cada cambio: con el
/// formulario entero redibujándose en cada tecla (y el guardado que vuelve del servidor), una
/// `TextField` atada directo perdía letras.
private struct CampoLocal: View {
    @Binding var valor: String
    let ejemplo: String
    let teclado: UIKeyboardType
    let mayusculas: Bool
    @State private var texto = ""
    @FocusState private var enfocado: Bool

    var body: some View {
        TextField(ejemplo, text: $texto)
            .multilineTextAlignment(.trailing)
            .font(Tema.mono(16))
            .keyboardType(teclado)
            .textInputAutocapitalization(mayusculas ? .characters : .words)
            .autocorrectionDisabled()
            .focused($enfocado)
            .onAppear { texto = valor }
            .onChange(of: texto) { _, t in
                let v = mayusculas ? t.uppercased() : t
                if v != valor { valor = v }
            }
            .onChange(of: valor) { _, v in
                // Lo que cambie desde afuera (el perfil del avión) entra; lo que se escribe no se pisa.
                if !enfocado, v != texto { texto = v }
            }
            .onChange(of: enfocado) { _, e in
                if !e, mayusculas, texto != texto.uppercased() { texto = texto.uppercased() }
            }
    }
}
