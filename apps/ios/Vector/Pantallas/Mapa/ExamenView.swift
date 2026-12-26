import SwiftUI

/// «Navegación de examen» (0.16): el ejercicio, lo que calculó el piloto y la corrección (`Examen`). El último
/// queda en el equipo: se puede cerrar para medir en la carta y volver.
struct ExamenView: View {
    let avion: Avion?
    let cerca: Punto?
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @State private var intento: Intento? = Intento.leer()
    @State private var noSePuede: String?
    @FocusState private var foco: Celda?

    struct Intento: Codable, Equatable {
        var ejercicio: Examen.Ejercicio
        /// Por tramo, lo escrito en cada campo.
        var escrito: [[String: String]]
        var corregido = false
        private static let clave = "vector.examen"
        static func leer() -> Intento? { UserDefaults.standard.data(forKey: clave).flatMap { try? JSONDecoder().decode(Intento.self, from: $0) } }
        func guardar() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.clave) } }
        func numeros(_ i: Int) -> [Examen.Campo: Double] {
            Dictionary(uniqueKeysWithValues: Examen.Campo.allCases.compactMap { c in escrito[i][c.rawValue].flatMap { Examen.leer($0, c) }.map { (c, $0) } })
        }
    }
    struct Celda: Hashable { var tramo: Int; var campo: Examen.Campo }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let i = intento { ejercicio(i) } else { elegir }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Tema.noche)
        .navigationTitle("Navegación de examen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if intento != nil { ToolbarItem(placement: .cancellationAction) { Button("Otra") { foco = nil; intento = nil } } }
            ToolbarItemGroup(placement: .keyboard) {
                Button("Anterior", systemImage: "chevron.up") { mover(-1) }
                Button("Siguiente", systemImage: "chevron.down") { mover(1) }
                Spacer()
                Button("Listo") { foco = nil }
            }
        }
        .onChange(of: intento) { intento?.guardar() }
        #if DEBUG
        .task {
            // Para las capturas: VECTOR_EXAMEN=1 arma uno con la ruta y lo contesta con errores de los de verdad.
            guard Config.desarrollo("VECTOR_EXAMEN") != nil else { return }
            while activa.puntos.count < 2 { try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return } }
            conMiRuta()
            guard var i = intento else { return }
            for (n, t) in i.ejercicio.tramos.enumerated() {
                guard let s = Examen.resolver(t, i.ejercicio) else { continue }
                for c in Examen.Campo.allCases { i.escrito[n][c.rawValue] = String(Int(s.valor(c).rounded())) }
                if n == 0 { i.escrito[n]["derrota"] = String(Int(s.derrotaT.rounded())); i.escrito[n]["rumbo"] = String(Int((s.derrotaT + s.correccion).rounded())) } else { i.escrito[n]["gs"] = String(Int(i.ejercicio.tasKt)); i.escrito[n]["litros"] = "" }
            }
            i.corregido = Config.desarrollo("VECTOR_EXAMEN") == "corregido"
            intento = i
        }
        #endif
    }

    // MARK: elegir

    private var elegir: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Calculala a mano y te la corrijo").font(Tema.display(26)).padding(.top, 18)
            Text("Con la carta, el plotter y el computador. Te digo qué está bien y, si algo no da, de dónde puede venir el error.")
                .font(.body).foregroundStyle(.secondary).padding(.top, 8).padding(.bottom, 20)
            opcion("Una ruta al azar", "Dos o tres tramos cerca tuyo, con un viento inventado", "dice") { alAzar() }
            opcion("La ruta que armaste", activa.puntos.count > 1 ? activa.ruta.texto : "Armá una en el Mapa, con al menos dos puntos", "point.topleft.down.to.point.bottomright.curvepath") { conMiRuta() }
                .disabled(activa.puntos.count < 2).opacity(activa.puntos.count < 2 ? 0.45 : 1)
            if let noSePuede { Text(noSePuede).font(.subheadline).foregroundStyle(Tema.aviso).padding(.top, 14) }
            Text(avionDelEjercicio).font(.footnote).foregroundStyle(.secondary).padding(.top, 14)
        }
        .padding(.horizontal, 20)
    }

    private var tas: Double { avion?.cruise_tas_kt.flatMap { $0 > 0 ? $0 : nil } ?? 90 }
    private var consumo: Double { avion?.fuel_burn_lph.flatMap { $0 > 0 ? $0 : nil } ?? 24 }
    private var avionDelEjercicio: String {
        let propios = (avion?.cruise_tas_kt ?? 0) > 0 && (avion?.fuel_burn_lph ?? 0) > 0
        return "Con \(Int(tas)) kt de TAS y \(Formato.horas(consumo, decimales: 0)) L/h" + (propios ? ", los del \(avion?.registration ?? "avión")." : ", inventados: elegí un avión con esos datos cargados para usar los tuyos.")
    }

    private func opcion(_ t: String, _ d: String, _ i: String, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            HStack(spacing: 16) {
                Image(systemName: i).font(.system(size: 20, weight: .semibold)).foregroundStyle(Tema.cian).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) { Text(t).font(.headline); Text(d).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 68).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { raya }
    }

    private func empezar(_ e: Examen.Ejercicio?, _ falla: String) {
        guard let e, e.tramos.allSatisfy({ Examen.resolver($0, e) != nil }) else { noSePuede = falla; return }
        noSePuede = nil
        intento = .init(ejercicio: e, escrito: Array(repeating: [:], count: e.tramos.count))
    }

    private func alAzar() {
        var azar = SystemRandomNumberGenerator()
        let c = datos.catalogo
        empezar(Examen.inventar(datos.datos?.aerodromos ?? [], cerca: cerca ?? activa.puntos.first?.punto ?? Punto(lat: -34.6, lon: -58.6), tramos: Int.random(in: 2...3), tasKt: tas, consumoLph: consumo,
                                variacion: { c.variacionW(cerca: $0) }, con: &azar), "No encontré aeródromos cerca para armarla. Probá con tu ruta.")
    }

    private func conMiRuta() {
        let p = activa.puntos, c = datos.catalogo
        let tramos = zip(p, p.dropFirst()).compactMap { a, b in c.variacionW(cerca: a.punto).map { Examen.Tramo(desde: a, hasta: b, variacionW: $0.rounded()) } }
        guard tramos.count == p.count - 1 else { noSePuede = "No tengo la variación de una parte de la ruta, así que no podría corregirla."; return }
        // El del pronóstico, redondeado como se lee en un papel; sin pronóstico, uno inventado.
        let viento = activa.vientos?.first.flatMap { $0 }.map { Viento(direccion: (($0.direccion / 10).rounded() * 10 + 359).truncatingRemainder(dividingBy: 360) + 1, velocidad: max(5, $0.velocidad.rounded())) }
            ?? Viento(direccion: Double(Int.random(in: 1...36) * 10), velocidad: Double(Int.random(in: 8...18)))
        empezar(.init(tramos: Array(tramos.prefix(6)), tasKt: tas, consumoLph: consumo, viento: viento), "Con ese viento no se puede seguir la ruta. Probá con una al azar.")
    }

    // MARK: el ejercicio

    @ViewBuilder
    private func ejercicio(_ i: Intento) -> some View {
        let e = i.ejercicio
        VStack(alignment: .leading, spacing: 4) {
            Text(([e.tramos[0].desde] + e.tramos.map(\.hasta)).map(Planilla.nombreCorto).joined(separator: "  ")).font(Tema.mono(19, .semibold))
            Text("TAS \(Int(e.tasKt)) kt · \(Formato.horas(e.consumoLph, decimales: 0)) L/h · viento \(Planilla.rumbo(e.viento.direccion))/\(Int(e.viento.velocidad)) verdadero")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        if i.corregido { resultado(i) }
        ForEach(e.tramos.indices, id: \.self) { n in tramo(i, n) }
        if !i.corregido {
            Button { foco = nil; withAnimation(.snappy) { intento?.corregido = true } } label: {
                Text("Corregir").font(.headline).foregroundStyle(Tema.noche).frame(maxWidth: .infinity, minHeight: 52).background(Tema.cian, in: Capsule())
            }
            .buttonStyle(.plain).padding(20)
            .disabled(e.tramos.indices.allSatisfy { i.numeros($0).isEmpty })
        }
        Text(Examen.textoTolerancias).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.top, 4)
    }

    private func resultado(_ i: Intento) -> some View {
        let notas = i.ejercicio.tramos.indices.flatMap { Examen.corregir(i.ejercicio.tramos[$0], i.ejercicio, i.numeros($0)).values }
        let bien = notas.filter(\.suma).count, vacios = notas.filter { $0 == .vacio }.count
        return VStack(alignment: .leading, spacing: 2) {
            Text(bien == notas.count ? "Todo bien" : "\(bien) de \(notas.count) bien").font(Tema.display(30)).foregroundStyle(bien == notas.count ? Tema.ok : .white)
            if vacios > 0 { Text(vacios == 1 ? "Uno quedó sin contestar" : "\(vacios) quedaron sin contestar").font(.subheadline).foregroundStyle(.secondary) }
            if bien < notas.count { Button("Corregir mis números") { withAnimation(.snappy) { intento?.corregido = false } }.font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian).buttonStyle(.plain).frame(minHeight: 44) }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { raya }
    }

    private func tramo(_ i: Intento, _ n: Int) -> some View {
        let t = i.ejercicio.tramos[n]
        let notas = i.corregido ? Examen.corregir(t, i.ejercicio, i.numeros(n)) : [:]
        let s = Examen.resolver(t, i.ejercicio)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Planilla.nombreCorto(t.desde)) → \(Planilla.nombreCorto(t.hasta))").font(Tema.mono(17, .semibold))
                Text([t.desde.nombre, t.hasta.nombre].filter { !$0.isEmpty }.joined(separator: " → ")).font(.footnote).foregroundStyle(.secondary)
                Text("Variación \(Int(abs(t.variacionW)))° \(t.variacionW >= 0 ? "oeste" : "este")").font(.footnote).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 22, alignment: .top)], alignment: .leading, spacing: 16) {
                ForEach(Examen.Campo.allCases, id: \.self) { c in celda(n, c, notas[c], s?.valor(c)) }
            }
            if i.corregido {
                DisclosureGroup("Cómo se hace") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(Examen.pasos(t, i.ejercicio).enumerated()), id: \.offset) { x in Text(x.element).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                }
                .font(.subheadline.weight(.semibold)).tint(Tema.cian)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .overlay(alignment: .top) { raya }
    }

    private func celda(_ n: Int, _ c: Examen.Campo, _ nota: Examen.Nota?, _ correcto: Double?) -> some View {
        let color: Color = switch nota { case .bien, .arrastre: Tema.ok; case .mal: Tema.mal; case .vacio: Tema.aviso; case nil: foco == Celda(tramo: n, campo: c) ? Tema.cian : .white.opacity(0.3) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(c.nombre).font(.footnote).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                TextField("", text: Binding(get: { intento?.escrito[n][c.rawValue] ?? "" }, set: { intento?.escrito[n][c.rawValue] = $0 }))
                    .keyboardType(.decimalPad).font(Tema.numero(24, .semibold)).focused($foco, equals: Celda(tramo: n, campo: c))
                    .disabled(nota != nil).accessibilityLabel("\(c.nombre), en \(c.unidad)")
                Text(c.unidad).font(.footnote).foregroundStyle(.secondary)
                if let nota { Image(systemName: nota.suma ? "checkmark" : nota == .vacio ? "minus" : "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(color).accessibilityLabel(nota.suma ? "Bien" : nota == .vacio ? "Sin contestar" : "Mal") }
            }
            .frame(minHeight: 40).contentShape(Rectangle()).onTapGesture { if nota == nil { foco = Celda(tramo: n, campo: c) } }
            Rectangle().fill(color).frame(height: nota == nil ? 1 : 2)
            Group {
                switch nota {
                case .mal(let m): Text("Era \(escribir(correcto, c)). \(m ?? "")")
                case .vacio: Text("Era \(escribir(correcto, c)).")
                case .arrastre(let m): Text("\(m) Lo correcto era \(escribir(correcto, c)).")
                default: EmptyView()
                }
            }
            .font(.footnote).foregroundStyle(.primary.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func escribir(_ v: Double?, _ c: Examen.Campo) -> String {
        guard let v else { return "—" }
        switch c {
        case .derrota, .rumbo: return Planilla.rumbo(v)
        case .distancia, .litros: return "\(Formato.horas(v)) \(c.unidad)"
        default: return "\(Int(v.rounded())) \(c.unidad)"
        }
    }

    private func mover(_ d: Int) {
        guard let f = foco, let i = intento else { return }
        let todos = i.ejercicio.tramos.indices.flatMap { n in Examen.Campo.allCases.map { Celda(tramo: n, campo: $0) } }
        if let k = todos.firstIndex(of: f), todos.indices.contains(k + d) { foco = todos[k + d] }
    }

    private var raya: some View { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
}
