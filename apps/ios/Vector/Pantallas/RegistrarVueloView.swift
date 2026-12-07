import SwiftUI

/// Lo que se sabe de un vuelo antes de cargarlo: el grabado con el GPS trae la ruta, la fecha,
/// el avión y los aterrizajes, **nunca horarios** (el libro va con los del avión).
struct PrellenadoVuelo: Hashable {
    var fecha: String?
    var origen: String?
    var destino: String?
    var avionId: String?
    var aterrizajes: Int?
    /// El plan de vuelo del que sale ("Registrar el vuelo" desde el plan): al guardar se une a él.
    var planVueloId: String? = nil
}

/// Registrar vuelo y corregirlo, nativo (0.7). Es el formulario de la web (`FlightLogForm`) con lo
/// que se usa en casi todo renglón —horarios, ruta, aterrizajes, finalidad, rol y noche— y el
/// reparto a mano para lo demás. El alumno tiene el suyo (`VueloAlumnoForm`): con instructor o
/// solo, de día o de noche. Los horarios se escriben en hora argentina o en UTC; se guardan en UTC.
struct RegistrarVueloView: View {
    enum Modo: Hashable {
        case nuevo(PrellenadoVuelo?)
        case corregir(Vuelo)
    }

    let modo: Modo
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @AppStorage("vector.horaLocal") private var horaLocal = true
    @AppStorage("vector.ultimoAvion") private var ultimoAvion = ""
    @AppStorage("vector.ultimaFinalidad") private var ultimaFinalidad = "VP"

    @State private var aviones: [Avion] = []
    @State private var alumno = false
    @State private var listo = false

    @State private var avionId = ""
    @State private var fecha = Date.now
    @State private var origen = ""
    @State private var destino = ""
    @State private var rutaSimulador = "LOCAL"
    @State private var salida = ""
    @State private var llegada = ""
    @State private var aterrizajes = 1
    @State private var finalidad = "VP"
    @State private var conInstructor = true
    @State private var copiloto = false
    @State private var noche = ""
    @State private var deNoche = false
    @State private var travesiaElegida: Bool?
    @State private var aMano = false
    @State private var columnas: [String: String] = [:]
    @State private var capota = ""
    @State private var imc = ""
    @State private var simPiloto = ""
    @State private var simInstructor = ""
    @State private var observaciones = ""

    @State private var guardando = false
    @State private var error: String?
    @State private var confirmarBorrar = false
    /// La misma alta dos veces (un toque doble, un reintento sin red) es un solo vuelo.
    @State private var clave = UUID().uuidString

    private static let argentina = TimeZone(identifier: "America/Argentina/Buenos_Aires")!

    private var corrigiendo: Vuelo? { if case .corregir(let v) = modo { return v }; return nil }
    private var avion: Avion? { aviones.first { $0.id == avionId } }
    private var esSimulador: Bool { avion?.is_simulator == true }

    private var salidaUtc: String { let s = Libro.normalizarHora(salida); return horaLocal ? Libro.aUtc(s) : s }
    private var llegadaUtc: String { let l = Libro.normalizarHora(llegada); return horaLocal ? Libro.aUtc(l) : l }
    private var total: Double { Libro.duracion(salidaUtc, llegadaUtc) }
    private var travesiaSugerida: Bool {
        let o = origen.trimmingCharacters(in: .whitespaces).uppercased(), d = destino.trimmingCharacters(in: .whitespaces).uppercased()
        return !o.isEmpty && !d.isEmpty && o != d
    }
    private var travesia: Bool { travesiaElegida ?? travesiaSugerida }

    var body: some View {
        Form {
            if !listo {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            } else {
                avionYFecha
                if esSimulador { simulador } else { rutaYHorarios }
                if !esSimulador { comoFue }
                if !esSimulador && !alumno { desglose }
                Section("Observaciones") {
                    TextField("Lo que quieras anotar", text: $observaciones, axis: .vertical).lineLimit(1...4)
                }
                .listRowBackground(Tema.tarjeta)
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
                        .listRowBackground(Tema.tarjeta)
                }
                if corrigiendo != nil {
                    Section {
                        Button("Borrar el vuelo", role: .destructive) { confirmarBorrar = true }
                            .confirmationDialog("¿Borrar este vuelo?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
                                Button("Borrar", role: .destructive) { Task { await borrar() } }
                            } message: {
                                Text("Se borra de tu bitácora. Si ya estaba en el CAD de ANAC, allá queda.")
                            }
                    }
                    .listRowBackground(Tema.tarjeta)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .environment(\.timeZone, Self.argentina)
        .environment(\.locale, Locale(identifier: "es_AR"))
        .navigationTitle(corrigiendo == nil ? "Registrar vuelo" : "Corregir el vuelo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                if guardando { ProgressView() } else {
                    Button("Guardar") { Task { await guardar() } }.disabled(!listo).fontWeight(.semibold)
                }
            }
        }
        .task { if !listo { await preparar() } }
        .sensoryFeedback(.error, trigger: error)
    }

    // MARK: - Secciones

    private var avionYFecha: some View {
        Section {
            Picker("Aeronave", selection: $avionId) {
                if avionId.isEmpty { Text("Elegí").tag("") }
                ForEach(aviones) { a in
                    Text([a.registration, a.type ?? a.icao ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).tag(a.id)
                }
            }
            DatePicker("Fecha", selection: $fecha, displayedComponents: .date)
        } footer: {
            if aviones.isEmpty { Text("Cargá tu avión en el Hangar de la web para poder registrar vuelos.") }
        }
        .listRowBackground(Tema.tarjeta)
    }

    private var rutaYHorarios: some View {
        Section {
            HStack {
                campoCodigo("Salida", $origen)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                campoCodigo("Llegada", $destino)
            }
            horarios
        } header: {
            Text("Ruta y horarios")
        } footer: {
            Text(pieHorarios)
        }
        .listRowBackground(Tema.tarjeta)
    }

    private var horarios: some View {
        Group {
            if !alumno {
                Picker("Horarios en", selection: $horaLocal) {
                    Text("Hora argentina").tag(true)
                    Text("UTC").tag(false)
                }
                .pickerStyle(.segmented)
            }
            HStack {
                campoHora("Despegue", $salida)
                campoHora("Aterrizaje", $llegada)
            }
            LabeledContent("Tiempo total") {
                Text(total > 0 ? "\(Formato.horas(total)) h" : "—").font(Tema.numero(17)).monospacedDigit()
            }
        }
    }

    private var pieHorarios: String {
        let s = Libro.normalizarHora(salida), l = Libro.normalizarHora(llegada)
        guard Libro.esHora(s), Libro.esHora(l) else { return "Los del avión, como en el libro: \"1405\" o \"14:05\"." }
        return horaLocal ? "Se guardan en UTC: \(salidaUtc) a \(llegadaUtc)." : "En hora argentina: \(Libro.aLocal(s)) a \(Libro.aLocal(l))."
    }

    private var comoFue: some View {
        Section("El vuelo") {
            Stepper(value: $aterrizajes, in: 0...99) {
                LabeledContent("Aterrizajes") { Text("\(aterrizajes)").monospacedDigit() }
            }
            if alumno {
                Toggle("Con instructor", isOn: $conInstructor)
                Toggle("De noche", isOn: $deNoche)
            } else {
                Picker("Finalidad", selection: $finalidad) {
                    ForEach(Libro.finalidades, id: \.0) { f in Text("\(f.0) · \(f.1)").tag(f.0) }
                }
            }
            Toggle(isOn: Binding(get: { travesia }, set: { travesiaElegida = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Travesía")
                    if travesiaElegida == nil { Text(travesiaSugerida ? "Por la ruta: sale y llega a lugares distintos" : "Por la ruta: un local").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .listRowBackground(Tema.tarjeta)
    }

    private var desglose: some View {
        Section {
            Toggle("Repartir a mano", isOn: $aMano.animation())
            if aMano {
                ForEach(Libro.columnas, id: \.clave) { c in
                    campoHoras(c.nombre, Binding(get: { columnas[c.clave] ?? "" }, set: { columnas[c.clave] = $0 }))
                }
                let suma = sumaAMano
                LabeledContent("Repartido") {
                    Text("\(Formato.horas(suma)) de \(Formato.horas(total)) h").monospacedDigit()
                        .foregroundStyle(suma > total + 0.05 ? Tema.mal : .secondary)
                }
            } else {
                Picker("Rol", selection: $copiloto) {
                    Text("Piloto").tag(false)
                    Text("Copiloto").tag(true)
                }
                .pickerStyle(.segmented)
                campoHoras("De noche", $noche)
            }
            campoHoras("Capota", $capota)
            campoHoras("Instrumentos (IMC)", $imc)
        } header: {
            Text("Desglose")
        } footer: {
            if !aMano {
                Text(copiloto ? "Todo el tiempo va como copiloto; de día lo que no fue de noche." : "Todo el tiempo va como piloto; de día lo que no fue de noche.")
            }
        }
        .listRowBackground(Tema.tarjeta)
    }

    private var simulador: some View {
        Section {
            TextField("Ruta (LOCAL)", text: Binding(get: { rutaSimulador }, set: { rutaSimulador = $0.uppercased() }))
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
            horarios
            campoHoras("Piloto en instrucción", $simPiloto, sugerido: total)
            campoHoras("Como instructor", $simInstructor)
            Picker("Finalidad", selection: $finalidad) {
                ForEach(Libro.finalidades, id: \.0) { f in Text("\(f.0) · \(f.1)").tag(f.0) }
            }
        } header: {
            Text("Sesión de simulador")
        } footer: {
            Text("Un simulador es un renglón del libro, no un vuelo: el tiempo total va en cero y las horas, en la columna de instrucción.")
        }
        .listRowBackground(Tema.tarjeta)
    }

    // MARK: - Campos

    private func campoCodigo(_ titulo: String, _ texto: Binding<String>) -> some View {
        TextField(titulo, text: Binding(get: { texto.wrappedValue }, set: { texto.wrappedValue = $0.uppercased() }))
            .textInputAutocapitalization(.characters).autocorrectionDisabled()
            .font(Tema.numero(19, .semibold))
            .multilineTextAlignment(.center)
    }

    private func campoHora(_ titulo: String, _ texto: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            TextField("HH:MM", text: texto)
                .keyboardType(.numbersAndPunctuation)
                .font(Tema.numero(22))
                .onSubmit { texto.wrappedValue = Libro.normalizarHora(texto.wrappedValue) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func campoHoras(_ titulo: String, _ texto: Binding<String>, sugerido: Double? = nil) -> some View {
        LabeledContent(titulo) {
            TextField(sugerido.map { $0 > 0 ? Formato.horas($0) : "0,0" } ?? "0,0", text: texto)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 90)
        }
    }

    private static func numero(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(t), v.isFinite, v >= 0 else { return nil }
        return (v * 10).rounded() / 10
    }

    private var sumaAMano: Double { Libro.columnas.reduce(0) { $0 + (Self.numero(columnas[$1.clave] ?? "") ?? 0) } }

    // MARK: - Cargar y guardar

    private func preparar() async {
        async let a = try? sesion.aviones()
        async let p = try? sesion.perfil()
        aviones = (await a ?? []).sorted { $0.registration < $1.registration }
        alumno = ((await p ?? nil)?.license_type ?? "").uppercased().contains("ALUMNO")
        if alumno { horaLocal = true }

        switch modo {
        case .nuevo(let pre):
            finalidad = alumno ? "INST" : ultimaFinalidad
            avionId = pre?.avionId ?? (aviones.contains { $0.id == ultimoAvion } ? ultimoAvion : aviones.first?.id ?? "")
            if let f = pre?.fecha, let d = Self.dia(f) { fecha = d }
            origen = pre?.origen ?? ""
            destino = pre?.destino ?? pre?.origen ?? ""
            if let n = pre?.aterrizajes { aterrizajes = n }
        case .corregir(let v):
            cargar(v)
        }
        listo = true
    }

    private func cargar(_ v: Vuelo) {
        avionId = v.aircraft_id ?? ""
        if let d = Self.dia(v.date) { fecha = d }
        let partes = v.route.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
        origen = partes.first ?? ""
        destino = partes.last ?? ""
        rutaSimulador = v.route
        let s = Vuelo.horaUtc(v.takeoff), l = Vuelo.horaUtc(v.landing)
        salida = horaLocal ? Libro.aLocal(s) : s
        llegada = horaLocal ? Libro.aLocal(l) : l
        aterrizajes = v.landings
        finalidad = v.purpose ?? "VP"
        conInstructor = finalidad == "INST"
        observaciones = v.remarks ?? ""
        let valores: [String: Double] = [
            "pic_day_loc": v.pic_day_loc ?? 0, "pic_day_tra": v.pic_day_tra ?? 0,
            "pic_night_loc": v.pic_night_loc ?? 0, "pic_night_tra": v.pic_night_tra ?? 0,
            "sic_day_loc": v.sic_day_loc ?? 0, "sic_day_tra": v.sic_day_tra ?? 0,
            "sic_night_loc": v.sic_night_loc ?? 0, "sic_night_tra": v.sic_night_tra ?? 0,
        ].filter { $0.value > 0 }
        columnas = valores.mapValues { Formato.horas($0) }
        capota = (v.capota ?? 0) > 0 ? Formato.horas(v.capota!) : ""
        imc = (v.imc_pil ?? 0) > 0 ? Formato.horas(v.imc_pil!) : ""
        simPiloto = (v.sim_pil_en_inst ?? 0) > 0 ? Formato.horas(v.sim_pil_en_inst!) : ""
        simInstructor = (v.sim_instructor ?? 0) > 0 ? Formato.horas(v.sim_instructor!) : ""
        // ¿Entra en el reparto simple? Un solo rol, local o travesía, y lo de día más lo de noche igual al total.
        let roles = Set(valores.keys.map { String($0.prefix(3)) })
        let tipos = Set(valores.keys.map { String($0.suffix(3)) })
        let suma = valores.values.reduce(0, +)
        if roles.count <= 1, tipos.count <= 1, abs(suma - v.duration) < 0.05 {
            copiloto = roles.first == "sic"
            if let t = tipos.first, (t == "tra") != travesiaSugerida { travesiaElegida = t == "tra" }
            let n = valores.filter { $0.key.contains("night") }.values.reduce(0, +)
            noche = n > 0 ? Formato.horas(n) : ""
            deNoche = n > 0
        } else {
            aMano = true
        }
    }

    private static func dia(_ iso: String) -> Date? {
        var c = DateComponents()
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        c.year = p[0]; c.month = p[1]; c.day = p[2]; c.hour = 12
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = argentina
        return cal.date(from: c)
    }

    private func guardar() async {
        error = nil
        guard !avionId.isEmpty else { error = "Elegí la aeronave."; return }
        let fechaTexto = Libro.hoy(fecha)
        guard let h = Libro.horarios(fecha: fechaTexto, salidaUtc: salidaUtc, llegadaUtc: llegadaUtc) else {
            error = "Revisá los horarios: van como \"1405\" o \"14:05\"."
            return
        }
        var cuerpo = VueloParaGuardar(
            aircraft_id: avionId, date: fechaTexto, route: "", landings: aterrizajes, duration: total,
            takeoff: h.takeoff, landing: h.landing, columnas: [:], purpose: finalidad,
            remarks: observaciones.trimmingCharacters(in: .whitespacesAndNewlines),
            clave_cliente: corrigiendo == nil ? clave : nil
        )
        guardando = true
        defer { guardando = false }

        if esSimulador {
            let piloto = Self.numero(simPiloto) ?? total, instructor = Self.numero(simInstructor) ?? 0
            guard piloto > 0 || instructor > 0 else { error = "Cargá las horas de simulador."; return }
            cuerpo.route = Libro.rutaSimulador(rutaSimulador)
            cuerpo.duration = 0
            cuerpo.landings = 0
            cuerpo.simPilEnInst = piloto
            cuerpo.simInstructor = instructor
        } else {
            guard total > 0 else { error = "El vuelo necesita un tiempo total mayor a cero."; return }
            guard let o = await CodigoAerodromo.canonico(origen) else { error = "No conozco el aeródromo de salida \"\(origen.uppercased())\"."; return }
            let d: String
            if destino.trimmingCharacters(in: .whitespaces).isEmpty { d = o } else {
                guard let x = await CodigoAerodromo.canonico(destino) else { error = "No conozco el aeródromo de llegada \"\(destino.uppercased())\"."; return }
                d = x
            }
            cuerpo.route = "\(o) \(d)"
            if alumno {
                cuerpo.purpose = conInstructor ? "INST" : "ENT"
                cuerpo.columnas = Libro.reparto(total: total, noche: deNoche ? total : 0, copiloto: false, travesia: travesia)
            } else if aMano {
                guard sumaAMano <= total + 0.05 else { error = "El reparto (\(Formato.horas(sumaAMano)) h) pasa el total del vuelo (\(Formato.horas(total)) h)."; return }
                cuerpo.columnas = columnas.compactMapValues { Self.numero($0) }
            } else {
                let n = Self.numero(noche) ?? 0
                guard n <= total + 0.05 else { error = "Lo de noche pasa el total del vuelo."; return }
                cuerpo.columnas = Libro.reparto(total: total, noche: n, copiloto: copiloto, travesia: travesia)
            }
            if !alumno {
                cuerpo.capota = Self.numero(capota)
                cuerpo.imcPil = Self.numero(imc)
                guard (cuerpo.capota ?? 0) <= total + 0.05, (cuerpo.imcPil ?? 0) <= total + 0.05 else { error = "La capota o los instrumentos pasan el total del vuelo."; return }
            }
        }

        do {
            if let v = corrigiendo {
                try await sesion.corregirVuelo(v.id, cuerpo)
            } else {
                let id = try await sesion.registrarVuelo(cuerpo)
                if case .nuevo(let pre) = modo, let plan = pre?.planVueloId, let id { await sesion.unirPlanAlVuelo(plan, id) }
            }
            ultimoAvion = avionId
            if !alumno { ultimaFinalidad = finalidad }
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrar() async {
        guard let v = corrigiendo else { return }
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.borrarVuelo(v.id)
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
