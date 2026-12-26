import SwiftUI
import Charts

/// Peso y balanceo con los datos del manual del avión (los carga el piloto, en las unidades del manual;
/// Vector no trae datos de ningún avión). La cuenta la hace la web (`/api/app/peso-balanceo`); acá se
/// carga, se llama con un respiro mientras se tipea y se dibuja sobre la envolvente.
/// `avion` y `quemado` (litros) llegan desde la ruta del Mapa.
struct PesoBalanceoView: View {
    var avion: String? = nil
    var quemado: Double? = nil

    @EnvironmentObject var sesion: Sesion
    @Environment(\.horizontalSizeClass) private var ancho
    @State private var aviones: [Avion] = []
    @State private var cargando = true
    @State private var error: String?
    @State private var avionId = ""
    @State private var perfiles: [String: PerfilPB] = [:]
    /// Lo que va hoy en cada avión: queda guardado y lo usa el plan de la ruta.
    @ObservedObject private var prep = Preparacion.shared
    @State private var quemadoL: Double = 0
    @State private var respuesta: RespuestaPB?
    @State private var errorCuenta: String?
    @State private var editando = false
    @State private var inicioPerfil: PerfilPB?

    private var actual: Avion? { aviones.first { $0.id == avionId } }
    private var perfil: PerfilPB? { perfiles[avionId] ?? actual?.perfilPB }

    private struct Entrada: Equatable { let avion: String; let perfil: PerfilPB?; let cargas: [String: Double]; let quemado: Double }
    private var entrada: Entrada { Entrada(avion: avionId, perfil: perfil, cargas: cargasDeHoy, quemado: quemadoL) }

    var body: some View {
        Group {
            if cargando {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos leer tus aviones", systemImage: "wifi.slash")
                } description: { Text(error) } actions: {
                    Button("Reintentar") { Task { await cargar() } }.buttonStyle(.borderedProminent).tint(Tema.cian)
                }
            } else if aviones.isEmpty {
                ContentUnavailableView("Sin aviones", systemImage: "airplane", description: Text("Primero agregá un avión en el Hangar."))
            } else {
                contenido
            }
        }
        .background(Tema.noche)
        .navigationTitle("Peso y balanceo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if perfil != nil {
                ToolbarItem(placement: .topBarTrailing) { Button("Datos del manual") { abrirEditor() } }
            }
        }
        .sheet(isPresented: $editando) {
            if let inicioPerfil, let a = actual {
                NavigationStack {
                    EditorManualView(avion: a, perfil: inicioPerfil) { nuevo in
                        perfiles[a.id] = nuevo
                        respuesta = nil
                    }
                }
            }
        }
        .task { await cargar() }
        .task(id: entrada) { await calcular() }
    }

    // MARK: Pantalla

    private var contenido: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if aviones.count > 1 {
                    Picker("Avión", selection: $avionId) {
                        ForEach(aviones) { a in Text("\(a.registration) · \(a.type ?? "")").tag(a.id) }
                    }
                    .pickerStyle(.menu).tint(Tema.cian)
                } else if let a = actual {
                    Text("\(a.registration) · \(a.type ?? "")").font(Tema.mono(14, .semibold))
                }

                if let p = perfil {
                    if ancho == .regular {
                        HStack(alignment: .top, spacing: 32) {
                            cargaDeHoy(p).frame(maxWidth: 420)
                            resultados(p).frame(maxWidth: .infinity)
                        }
                    } else {
                        cargaDeHoy(p)
                        resultados(p)
                    }
                } else {
                    sinDatos
                }
                Text("Una ayuda para la cuenta: los datos son los del manual y la última pesada de tu avión, y los cargás vos. El combustible se pasa a peso con la densidad de la AVGAS (0,72 kg/L). Manda el manual del avión.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var sinDatos: some View {
        Tarjeta(titulo: "Datos del manual") {
            Text("Este avión todavía no tiene los datos del manual. Copiá el peso vacío, las estaciones, los máximos y la envolvente del centro de gravedad: se guardan en el avión y los cargás una sola vez.")
                .foregroundStyle(.secondary)
            Button("Cargar los datos del manual") { abrirEditor() }
                .buttonStyle(.borderedProminent).tint(Tema.cian).foregroundStyle(Tema.noche)
        }
    }

    private func cargaDeHoy(_ p: PerfilPB) -> some View {
        Tarjeta(titulo: "La carga de hoy") {
            VStack(spacing: 4) {
                ForEach(p.estaciones) { e in
                    HStack {
                        Text(e.nombre).font(.body)
                        Spacer(minLength: 8)
                        CampoNumero(
                            valor: carga(e, p),
                            unidad: e.esCombustible ? "L" : p.unidadPeso
                        )
                        .accessibilityLabel(e.nombre)
                    }
                    .frame(minHeight: 48)
                }
                HStack {
                    Text("Se quema en el vuelo").font(.body)
                    Spacer(minLength: 8)
                    CampoNumero(valor: $quemadoL, unidad: "L").accessibilityLabel("Combustible que se quema en el vuelo")
                }
                .frame(minHeight: 48)
            }
        }
    }

    /// Con un solo tanque, los litros son los mismos que los del plan de la ruta: se cargan una vez.
    private func carga(_ e: EstacionPB, _ p: PerfilPB) -> Binding<Double> {
        let unTanque = e.esCombustible && p.estaciones.filter(\.esCombustible).count == 1
        return Binding(get: { (unTanque ? prep.litros[avionId] : nil) ?? prep.cargas[avionId]?[e.id] ?? 0 }, set: { v in
            prep.cargas[avionId, default: [:]][e.id] = v
            if unTanque { prep.litros[avionId] = v }
        })
    }

    /// Lo que se manda a la cuenta: las cargas, con los litros del plan en su tanque.
    private var cargasDeHoy: [String: Double] {
        var c = prep.cargas[avionId] ?? [:]
        if let t = perfil?.estaciones.filter(\.esCombustible), t.count == 1, let l = prep.litros[avionId] { c[t[0].id] = l }
        return c
    }

    @ViewBuilder private func resultados(_ p: PerfilPB) -> some View {
        Tarjeta(titulo: "Despegue y aterrizaje") {
            if let r = respuesta?.resultado {
                banda(r)
                HStack(alignment: .top, spacing: 12) {
                    estado("Despegue", r.despegue, p)
                    estado("Aterrizaje", r.aterrizaje, p)
                }
                GraficoEnvolvente(perfil: p, resultado: r).frame(height: ancho == .regular ? 340 : 260)
            } else if let f = respuesta?.falta, !f.isEmpty {
                Label("Falta \(f.joined(separator: ", ")).", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tema.aviso)
                Button("Completar los datos del manual") { abrirEditor() }.tint(Tema.cian)
            } else if let errorCuenta {
                Label(errorCuenta, systemImage: "xmark.octagon.fill").foregroundStyle(Tema.mal)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            // Con un resultado a la vista, un error de la cuenta siguiente no lo tapa: se dice abajo.
            if respuesta?.resultado != nil, let errorCuenta {
                Label("\(errorCuenta) Esto es lo último que se pudo calcular.", systemImage: "wifi.slash").font(.footnote).foregroundStyle(Tema.aviso)
            }
        }
    }

    private func banda(_ r: ResultadoPB) -> some View {
        let ok = r.avisos.isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            if ok {
                Label("Dentro de los límites al despegue y al aterrizaje.", systemImage: "checkmark.circle.fill").foregroundStyle(Tema.ok)
            } else {
                ForEach(r.avisos, id: \.self) { a in Label(a, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
            }
        }
        .font(.subheadline)
    }

    private func estado(_ nombre: String, _ e: EstadoPB, _ p: PerfilPB) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Rotulo(nombre)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Formato.horas(e.peso, decimales: 1)).font(Tema.numero(26))
                Text(p.unidadPeso).font(.footnote).foregroundStyle(.secondary)
            }
            Text("CG \(Formato.horas(e.cg, decimales: 3)) \(p.unidadBrazo)").font(Tema.mono(13)).foregroundStyle(.secondary)
            Label(e.excedeMaximo ? "Excede el máximo" : e.dentro ? "Dentro de la envolvente" : "Fuera de la envolvente",
                  systemImage: e.bien ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(e.bien ? Tema.ok : Tema.mal)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Datos

    private func cargar() async {
        do {
            let todos = try await sesion.aviones().filter { $0.is_simulator != true }
            aviones = todos
            if avionId.isEmpty || !todos.contains(where: { $0.id == avionId }) {
                avionId = todos.first(where: { $0.id == avion })?.id ?? todos.first?.id ?? ""
                if let quemado, quemadoL == 0 { quemadoL = quemado }
            }
            error = nil
        } catch {
            if aviones.isEmpty { self.error = error.localizedDescription }
        }
        cargando = false
    }

    private func calcular() async {
        guard let p = perfil else { respuesta = nil; return }
        // Con un respiro: la cuenta es de la web y no se pide por cada tecla.
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        do {
            let r = try await sesion.calcularPesoBalanceo(perfil: p, cargas: cargasDeHoy, quemadoL: quemadoL)
            if Task.isCancelled { return }
            respuesta = r
            errorCuenta = nil
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            errorCuenta = error.localizedDescription
        }
    }

    private func abrirEditor() {
        Task {
            if let p = perfil { inicioPerfil = p }
            else {
                var nuevo = (try? await sesion.perfilPBParaEmpezar()) ?? PerfilPB(unidadPeso: "kg", unidadBrazo: "m", vacio: .init(peso: 0, brazo: 0), estaciones: [], maxDespegue: 0, maxAterrizaje: nil, envolvente: [])
                // El tanque del Hangar es el máximo del combustible.
                if let cap = actual?.fuel_capacity_l {
                    nuevo.estaciones = nuevo.estaciones.map { var e = $0; if e.esCombustible { e.max = cap }; return e }
                }
                inicioPerfil = nuevo
            }
            editando = true
        }
    }
}

/// La envolvente del centro de gravedad (el brazo en x, el peso en y) con el despegue y el aterrizaje:
/// en rojo si quedan afuera.
struct GraficoEnvolvente: View {
    let perfil: PerfilPB
    let resultado: ResultadoPB

    private var vertices: [CGPoint] { perfil.envolvente.compactMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } }

    private var dominio: (x: ClosedRange<Double>, y: ClosedRange<Double>) {
        var xs = vertices.map { Double($0.x) } + [resultado.despegue.cg, resultado.aterrizaje.cg]
        var ys = vertices.map { Double($0.y) } + [resultado.despegue.peso, resultado.aterrizaje.peso]
        if xs.isEmpty { xs = [0, 1] }
        if ys.isEmpty { ys = [0, 1] }
        let (x0, x1, y0, y1) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
        let mx = (x1 - x0) * 0.08, my = (y1 - y0) * 0.08
        return ((x0 - (mx == 0 ? 1 : mx))...(x1 + (mx == 0 ? 1 : mx)), (y0 - (my == 0 ? 1 : my))...(y1 + (my == 0 ? 1 : my)))
    }

    private var colorDespegue: Color { resultado.despegue.bien ? Tema.ok : Tema.mal }
    private var colorAterrizaje: Color { resultado.aterrizaje.bien ? Tema.ok : Tema.mal }

    private var cerrado: [CGPoint] { vertices + (vertices.first.map { [$0] } ?? []) }

    @ChartContentBuilder private var marcas: some ChartContent {
        let d = resultado.despegue, a = resultado.aterrizaje
        ForEach(Array(cerrado.enumerated()), id: \.offset) { _, v in
            LineMark(x: .value("Brazo", Double(v.x)), y: .value("Peso", Double(v.y)), series: .value("Serie", "envolvente"))
                .foregroundStyle(Tema.cian)
                .lineStyle(StrokeStyle(lineWidth: 2))
        }
        LineMark(x: .value("Brazo", d.cg), y: .value("Peso", d.peso), series: .value("Serie", "vuelo"))
            .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        LineMark(x: .value("Brazo", a.cg), y: .value("Peso", a.peso), series: .value("Serie", "vuelo"))
            .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        PointMark(x: .value("Brazo", d.cg), y: .value("Peso", d.peso))
            .foregroundStyle(colorDespegue).symbolSize(110)
        PointMark(x: .value("Brazo", a.cg), y: .value("Peso", a.peso))
            .foregroundStyle(colorAterrizaje).symbolSize(110)
    }

    var body: some View {
        let dom = dominio
        Chart { marcas }
            .chartXScale(domain: dom.x)
            .chartYScale(domain: dom.y)
            .chartXAxisLabel("Brazo (\(perfil.unidadBrazo))", alignment: .center)
            .chartYAxisLabel("Peso (\(perfil.unidadPeso))", position: .leading)
            .chartOverlay { proxy in relleno(proxy) }
            .accessibilityLabel("La envolvente del centro de gravedad con el despegue y el aterrizaje")
            .accessibilityValue("Despegue \(resultado.despegue.bien ? "dentro" : "fuera") de los límites, aterrizaje \(resultado.aterrizaje.bien ? "dentro" : "fuera")")
    }

    /// El relleno de la envolvente: un polígono (Charts no dibuja áreas libres).
    private func relleno(_ proxy: ChartProxy) -> some View {
        GeometryReader { geo in
            if let marco = proxy.plotFrame.map({ geo[$0] }), vertices.count >= 3 {
                Path { p in
                    for (i, v) in vertices.enumerated() {
                        guard let x = proxy.position(forX: Double(v.x)), let y = proxy.position(forY: Double(v.y)) else { continue }
                        let pt = CGPoint(x: marco.minX + x, y: marco.minY + y)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                    p.closeSubpath()
                }
                .fill(Tema.cian.opacity(0.12))
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Editor de los datos del manual

private struct EditorManualView: View {
    let avion: Avion
    let alGuardar: (PerfilPB) -> Void
    @State private var p: PerfilPB
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var guardando = false
    @State private var error: String?

    init(avion: Avion, perfil: PerfilPB, alGuardar: @escaping (PerfilPB) -> Void) {
        self.avion = avion
        self.alGuardar = alGuardar
        _p = State(initialValue: perfil)
    }

    private var falta: [String] {
        var f: [String] = []
        if !(p.vacio.peso > 0) { f.append("el peso vacío") }
        if p.vacio.brazo == 0 { f.append("el brazo del peso vacío") }
        if !(p.maxDespegue > 0) { f.append("el peso máximo de despegue") }
        if p.estaciones.isEmpty { f.append("al menos una estación de carga") }
        if p.envolvente.count < 3 { f.append("la envolvente (tres puntos o más)") }
        return f
    }

    var body: some View {
        Form {
            Section {
                Text("Copialos del manual de tu avión y de la última pesada, en las unidades del manual. Se guardan en el avión.")
                    .font(.footnote).foregroundStyle(.secondary)
                Picker("Peso en", selection: $p.unidadPeso) { Text("kg").tag("kg"); Text("lb").tag("lb") }
                Picker("Brazo en", selection: $p.unidadBrazo) {
                    ForEach(["m", "cm", "mm", "in"], id: \.self) { Text($0).tag($0) }
                }
            }
            Section("Avión vacío") {
                fila("Peso vacío", $p.vacio.peso, p.unidadPeso)
                fila("Brazo vacío", $p.vacio.brazo, p.unidadBrazo)
                fila("Máx. de despegue", $p.maxDespegue, p.unidadPeso)
                fila("Máx. de aterrizaje", Binding(get: { p.maxAterrizaje ?? 0 }, set: { p.maxAterrizaje = $0 > 0 ? $0 : nil }), p.unidadPeso)
            }
            Section("Estaciones de carga") {
                ForEach($p.estaciones) { $e in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Nombre", text: $e.nombre).font(.body.weight(.semibold))
                        fila("Brazo", $e.brazo, p.unidadBrazo)
                        fila(e.esCombustible ? "Máx. (litros)" : "Máx.", Binding(get: { e.max ?? 0 }, set: { e.max = $0 > 0 ? $0 : nil }), e.esCombustible ? "L" : p.unidadPeso)
                        Toggle("Es combustible (se carga en litros)", isOn: Binding(get: { e.esCombustible }, set: { e.combustible = $0 ? true : nil })).tint(Tema.cian)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { p.estaciones.remove(atOffsets: $0) }
                Button { p.estaciones.append(EstacionPB(id: "e\(Int(Date().timeIntervalSince1970 * 1000))", nombre: "Pasajeros atrás", brazo: 0)) } label: {
                    Label("Agregar una estación", systemImage: "plus")
                }
            }
            Section {
                ForEach(p.envolvente.indices, id: \.self) { i in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(Tema.mono(12, .semibold)).foregroundStyle(.secondary).frame(width: 18)
                        fila("Brazo", Binding(get: { p.envolvente[i][0] }, set: { p.envolvente[i][0] = $0 }), p.unidadBrazo)
                        fila("Peso", Binding(get: { p.envolvente[i][1] }, set: { p.envolvente[i][1] = $0 }), p.unidadPeso)
                    }
                }
                .onDelete { p.envolvente.remove(atOffsets: $0) }
                Button { p.envolvente.append([0, 0]) } label: { Label("Agregar un vértice", systemImage: "plus") }
            } header: { Text("Envolvente del CG") } footer: { Text("Los vértices en orden, cada uno con su brazo y su peso.") }

            if !falta.isEmpty { Section { Label("Falta \(falta.joined(separator: ", ")).", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.aviso) } }
            if let error { Section { Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(Tema.mal) } }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Datos del manual")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            ToolbarItem(placement: .confirmationAction) {
                Button { Task { await guardar() } } label: { if guardando { ProgressView() } else { Text("Guardar").bold() } }
                    .disabled(guardando || !falta.isEmpty)
            }
        }
    }

    private func fila(_ titulo: String, _ valor: Binding<Double>, _ unidad: String) -> some View {
        HStack {
            Text(titulo).foregroundStyle(.secondary).font(.subheadline)
            Spacer(minLength: 8)
            CampoNumero(valor: valor, unidad: unidad).accessibilityLabel(titulo)
        }
        .frame(minHeight: 44)
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        do {
            try await sesion.guardarPesoBalanceo(avionId: avion.id, perfil: p)
            alGuardar(p)
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Un número escrito a mano, con coma o punto decimal (`es_AR`). Guarda el texto aparte para no perder
/// teclas cuando el formulario se vuelve a dibujar con cada una (mismo problema que `CampoLocal` del plan).
struct CampoNumero: View {
    @Binding var valor: Double
    var unidad: String? = nil
    @State private var texto = ""
    @FocusState private var enfocado: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField("0", text: $texto)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(Tema.mono(16))
                .frame(minWidth: 70, maxWidth: 110)
                .focused($enfocado)
                .onAppear { texto = Self.mostrar(valor) }
                .onChange(of: texto) { _, t in
                    let n = Self.leer(t)
                    if n != valor { valor = n }
                }
                .onChange(of: valor) { _, v in
                    // Lo que cambie desde afuera entra; lo que se está escribiendo no se pisa.
                    if !enfocado, Self.leer(texto) != v { texto = Self.mostrar(v) }
                }
                .onChange(of: enfocado) { _, e in if !e { texto = Self.mostrar(valor) } }
            if let unidad { Text(unidad).font(.footnote).foregroundStyle(.secondary).frame(minWidth: 18, alignment: .leading) }
        }
    }

    private static func leer(_ t: String) -> Double {
        Double(t.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private static func mostrar(_ v: Double) -> String {
        if v == 0 { return "" }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 4
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
}
