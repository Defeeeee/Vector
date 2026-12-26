import Charts
import SwiftUI

/// La planilla de la ruta: los puntos (se reordenan y se borran ahí mismo), el avión, la altitud y el
/// viento, el perfil con el terreno y los espacios, el combustible y lo que se puede hacer con ella.
struct PanelDeRuta: View {
    let aviones: [Avion]
    let lectura: Lectura?
    let abrir: (MapaView.Hoja) -> Void
    /// Adentro del panel del iPad no lleva título propio.
    var enPanel = false
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @Environment(\.dismiss) private var cerrar
    @AppStorage("vector.ruta.noche") private var noche = false
    @State private var corte: CorteDeRuta?
    @State private var cortando = false
    @State private var pidiendoViento = false
    @State private var pidiendoNombre = false
    @State private var nombre = ""
    @State private var bajando: (Int, Int)?
    @State private var mensaje: (texto: String, mal: Bool)?

    private var avion: Avion? { aviones.first { $0.id == activa.avionId } }
    private var volando: Bool { grabador.estado != .quieto }

    var body: some View {
        let puntos = activa.puntos
        let tramos = Planilla.tramos(puntos, avion: avion, vientos: activa.vientos, catalogo: datos.catalogo)
        let t = Planilla.totales(tramos)
        List {
            Section {
                if puntos.isEmpty {
                    Button { abrir(.buscar) } label: { Label("Buscá un punto o escribí la ruta", systemImage: "magnifyingglass") }
                }
                ForEach(Array(puntos.enumerated()), id: \.offset) { i, p in fila(i, p, i > 0 ? tramos[i - 1] : nil) }
                    .onDelete { i in if let k = i.first { activa.editar { $0.quitar(k) } } }
                    .onMove { de, a in activa.editar { $0.mover(de: de, a: a) } }
                if tramos.count > 1 {
                    HStack {
                        Text("Total").font(.headline)
                        Spacer()
                        Text([Aviso.nmCorto(t.nm) + " NM", t.minutos.map { ResumenDeRuta.reloj($0) + " h" }, t.litros.map { "\(Int($0.rounded(.up))) L" }].compactMap { $0 }.joined(separator: " · "))
                            .font(Tema.mono(14, .semibold))
                    }
                }
            } header: {
                HStack(spacing: 20) {
                    Rotulo("Ruta")
                    Spacer()
                    if !activa.historia.isEmpty { boton("arrow.uturn.backward", "Deshacer") { activa.deshacer() } }
                    if puntos.count > 1, !volando { boton("arrow.up.arrow.down", "Invertir la ruta") { activa.editar { $0.invertir() } } }
                    if !puntos.isEmpty { boton("trash", "Borrar la ruta") { activa.borrar() } }
                    boton("plus", "Sumar un punto") { abrir(.buscar) }
                }
                .padding(.bottom, 4)
            }
            .listRowBackground(Color.clear)

            if puntos.count > 1 {
                Section {
                    Picker("Avión", selection: $activa.avionId) {
                        Text("Sin elegir").tag(String?.none)
                        ForEach(aviones) { a in Text([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")).tag(Optional(a.id)) }
                    }
                    Stepper(value: $activa.altitudFt, in: 500...17_500, step: 500) {
                        LabeledContent("Altitud", value: "\(Formato.entero(Int(activa.altitudFt))) ft")
                    }
                    if (avion?.cruise_tas_kt ?? 0) > 0 {
                        Button { Task { await pedirViento(tramos) } } label: {
                            HStack {
                                Label(activa.vientos == nil ? "Sumar el viento pronosticado" : "Con el viento saliendo ahora", systemImage: "wind")
                                Spacer()
                                if pidiendoViento { ProgressView() }
                            }
                        }
                        .disabled(pidiendoViento)
                    }
                } footer: {
                    if avion != nil, (avion?.cruise_tas_kt ?? 0) == 0 { Text("Cargá la velocidad de crucero en el Hangar para ver el tiempo y el combustible.") }
                    else if let v = avion?.cruise_tas_kt { Text("A \(Int(v)) kt de TAS\(activa.vientos == nil ? ", sin viento" : ", viento de Open-Meteo a esa altitud"). Sin el ascenso ni el rodaje.") }
                }
                .listRowBackground(Color.clear)

                Section {
                    if let corte { PerfilVertical(corte: corte, altitudFt: activa.altitudFt, avion: volando ? lectura : nil, ruta: puntos) }
                    else if cortando { ProgressView("Leyendo el terreno…").frame(maxWidth: .infinity, minHeight: 160) }
                    else { Text("Esta ruta no tiene perfil.").foregroundStyle(.secondary) }
                } header: { Rotulo("Perfil") }
                .listRowBackground(Color.clear)

                combustible(t)
                acciones(puntos)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(enPanel ? "" : "Ruta")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !enPanel { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } } }
        .task(id: puntos) {
            guard puntos.count > 1 else { corte = nil; return }
            // Arrastrando un punto la ruta cambia seguido: se corta cuando se queda quieta.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            cortando = true
            let c = await CorteDeRuta.armar(puntos, espacios: datos.datos?.espacios ?? [])
            if !Task.isCancelled { corte = c; cortando = false }
        }
        .alert("Guardar la ruta", isPresented: $pidiendoNombre) {
            TextField("Nombre", text: $nombre)
            Button("Guardar") { Task { await guardar() } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func boton(_ i: String, _ n: String, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) { Image(systemName: i).font(.system(size: 16, weight: .semibold)).foregroundStyle(Tema.cian).frame(width: 30, height: 34).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(n)
    }

    private func fila(_ i: Int, _ p: PuntoRuta, _ t: TramoRuta?) -> some View {
        let volado = volando && i < grabador.proximo, ahora = volando && i == grabador.proximo
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Planilla.nombreCorto(p)).font(Tema.mono(17, .semibold)).foregroundStyle(ahora ? Tema.cian : volado ? .secondary : .primary)
                Text(p.nombre).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let t {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Planilla.rumbo(t.derrota))\(t.magnetico ? "" : "V")  \(Aviso.nmCorto(t.nm)) NM").font(Tema.mono(14, .semibold))
                    Text([t.minutos.map(ResumenDeRuta.reloj), t.litros.map { "\(Int($0.rounded(.up))) L" }, t.viento.map { "viento \(String(format: "%03d", Int($0.direccion.rounded()) % 360))/\(Int($0.velocidad.rounded()))" }].compactMap { $0 }.joined(separator: " · "))
                        .font(Tema.mono(12)).foregroundStyle(.secondary)
                }
                .opacity(volado ? 0.5 : 1)
            }
            Menu {
                if volando, lectura != nil {
                    Button("Directo a \(Planilla.nombreCorto(p))", systemImage: "arrow.right") { activa.directoA(p) }
                    if !ahora, i > 0 { Button("Ir a este tramo", systemImage: "arrow.forward.to.line") { grabador.elegirProximo(i) } }
                }
                Button("Quitar", systemImage: "minus.circle", role: .destructive) { activa.editar { $0.quitar(i) } }
            } label: { Image(systemName: "ellipsis").frame(width: 34, height: 40).contentShape(Rectangle()) }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Opciones de \(Planilla.nombreCorto(p))")
        }
    }

    @ViewBuilder
    private func combustible(_ t: Planilla.Totales) -> some View {
        if let litros = t.litros, let consumo = avion?.fuel_burn_lph, let r = datos.datos?.reservaVfr {
            let min = noche ? r.nocturnoMin : r.diurnoMin
            let reserva = min / 60 * consumo
            Section {
                Toggle("De noche", isOn: $noche).tint(Tema.cian)
                LabeledContent("Vuelo", value: "\(Int(litros.rounded(.up))) L")
                LabeledContent("Reserva de \(Int(min)) min", value: "\(Int(reserva.rounded(.up))) L")
                LabeledContent("Mínimo para salir", value: "\(Int((litros + reserva).rounded(.up))) L").font(.headline)
                if let c = avion?.fuel_capacity_l, c > 0, litros + reserva > c {
                    Label("Es más de lo que entra en el avión (\(Int(c)) L).", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal)
                }
            } header: { Rotulo("Combustible") } footer: {
                Text("Reserva según la \(r.fuente). Sin rodaje, ascenso, alternativa ni demoras: es el mínimo, no lo recomendable.")
            }
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func acciones(_ puntos: [PuntoRuta]) -> some View {
        Section {
            Button { nombre = "\(Planilla.nombreCorto(puntos[0]))–\(Planilla.nombreCorto(puntos.last!))"; pidiendoNombre = true } label: { Label("Guardar la ruta", systemImage: "bookmark") }
            if let cartas = datos.datos?.cartas {
                Button { Task { await bajar(cartas, puntos) } } label: {
                    if let (n, total) = bajando { Label("Guardando… \(n) de \(total)", systemImage: "arrow.down.circle") }
                    else { Label("Guardar para volar sin señal", systemImage: "arrow.down.circle") }
                }
                .disabled(bajando != nil)
            }
            if let m = mensaje { Text(m.texto).font(.footnote).foregroundStyle(m.mal ? Tema.mal : Tema.ok) }
        } footer: {
            Text("Sin señal quedan las cartas del AIP y el terreno a lo largo de la ruta; los aeródromos, espacios y frecuencias ya están en la app. El fondo del mapa es de Apple y sólo se ve lo que ya miraste.")
        }
        .listRowBackground(Color.clear)
    }

    private func pedirViento(_ tramos: [TramoRuta]) async {
        pidiendoViento = true
        defer { pidiendoViento = false }
        do {
            let v = try await sesion.vientos(tramos, altitudFt: activa.altitudFt)
            // La ruta pudo cambiar mientras tanto.
            if v.count == activa.puntos.count - 1 { activa.vientos = v }
            if v.contains(where: { $0 == nil }) { mensaje = ("En algún tramo no hay pronóstico: ahí va sin viento.", true) }
        } catch { mensaje = ("No se pudo leer el viento. \(error.localizedDescription)", true) }
    }

    private func guardar() async {
        do {
            try await sesion.guardarRuta(nombre: nombre, ruta: activa.ruta.texto, avionId: activa.avionId)
            mensaje = ("Ruta guardada.", false)
        } catch { mensaje = (error.localizedDescription, true) }
    }

    private func bajar(_ cartas: DatosVuelo.Cartas, _ puntos: [PuntoRuta]) async {
        bajando = (0, 1)
        let (listas, total) = await CapaCarta.guardarParaVolar(cartas, puntos.map(\.punto)) { n, t in bajando = (n, t) }
        // El terreno se guarda al leerlo para el perfil.
        let terreno = corte?.terrenoCompleto == true
        bajando = nil
        mensaje = listas == total
            ? ("Listo para volar sin señal: las cartas\(terreno ? " y el terreno" : "") de la ruta.\(terreno ? "" : " Falta el terreno de algún tramo.")", !terreno)
            : ("Faltaron \(total - listas) de \(total) partes de las cartas. Probá de nuevo con mejor señal.", true)
    }
}

/// El corte vertical: el terreno, los espacios que cruza la ruta y a qué altitud vas.
struct PerfilVertical: View {
    let corte: CorteDeRuta
    let altitudFt: Double
    let avion: Lectura?
    let ruta: [PuntoRuta]

    private var techo: Double {
        let t = corte.terrenoMaximo?.terrenoFt ?? 0
        return max(altitudFt, avion?.altitudFt ?? 0, t) * 1.25 + 1500
    }

    /// Por dónde va el avión: el tramo más cercano, más lo que hizo de él.
    private var avance: Double? {
        guard let a = avion else { return nil }
        let p = Punto(lat: a.lat, lon: a.lon), q = ruta.map(\.punto)
        guard let (i, nm) = RutaEditable.tramoCercano(q, p), nm < 10, corte.puntos.count == q.count else { return nil }
        return min(corte.puntos[i + 1].nm, corte.puntos[i].nm + Nav.distanciaNm(q[i], p))
    }

    private func color(_ tipo: String) -> Color { switch tipo { case "TMA": .blue; case "CTR": .pink; default: .purple } }

    /// Los que a la altitud elegida se cruzan (o no se sabe).
    private var cruza: [CorteDeRuta.Tramo] {
        corte.espacios.filter { t in
            guard let piso = t.espacio.pisoFt, let techo = t.espacio.techoFt else { return true }
            return t.espacio.pisoAgl || (altitudFt >= piso && altitudFt <= techo)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Chart {
                ForEach(corte.espacios) { t in
                    RectangleMark(xStart: .value("Desde", t.desdeNm), xEnd: .value("Hasta", t.hastaNm),
                                  yStart: .value("Piso", min(techo, t.espacio.pisoAgl ? 0 : t.espacio.pisoFt ?? 0)), yEnd: .value("Techo", min(techo, t.espacio.techoFt ?? techo)))
                        .foregroundStyle(color(t.espacio.tipo).opacity(0.22))
                }
                ForEach(Array(corte.muestras.enumerated()), id: \.offset) { _, m in
                    if let h = m.terrenoFt {
                        AreaMark(x: .value("NM", m.nm), yStart: .value("Base", 0), yEnd: .value("Terreno", h), series: .value("Serie", "terreno"))
                            .foregroundStyle(h > altitudFt - 500 ? Tema.mal : h > altitudFt - 1000 ? Tema.aviso : Color(red: 0.42, green: 0.36, blue: 0.28))
                    }
                }
                RuleMark(y: .value("Altitud", altitudFt)).foregroundStyle(.white).lineStyle(.init(lineWidth: 2, dash: [6, 4]))
                ForEach(Array(corte.puntos.enumerated()), id: \.offset) { _, p in
                    RuleMark(x: .value("Punto", p.nm)).foregroundStyle(.white.opacity(0.25)).lineStyle(.init(lineWidth: 0.5))
                }
                if let x = avance, let y = avion?.altitudFt {
                    PointMark(x: .value("Avión", x), y: .value("Alt", min(techo, y))).foregroundStyle(Tema.cian).symbolSize(90)
                }
            }
            .chartXScale(domain: 0...max(1, corte.totalNm))
            .chartYScale(domain: 0...techo)
            .chartXAxis {
                AxisMarks(values: corte.puntos.map(\.nm)) { v in
                    AxisValueLabel(anchor: v.index == 0 ? .topLeading : v.index == corte.puntos.count - 1 ? .topTrailing : .top, collisionResolution: .greedy) { Text(corte.puntos[v.index].nombre).font(Tema.mono(10, .semibold)) }
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisValueLabel { Text(Formato.entero(Int(v.as(Double.self) ?? 0))).font(Tema.mono(10)) }
            } }
            .frame(height: 190)
            .accessibilityLabel("Perfil de la ruta: terreno y espacios aéreos")

            if corte.terrenoCompleto, let m = corte.terrenoMaximo, let h = m.terrenoFt {
                Text("Lo más alto a 2 NM de la ruta: \(Formato.entero(Int((h / 10).rounded(.up)) * 10)) ft, a \(Int(m.nm.rounded())) NM de la salida.")
                    .font(.subheadline).foregroundStyle(h > altitudFt - 500 ? Tema.mal : h > altitudFt - 1000 ? Tema.aviso : .primary)
            } else {
                Text("Falta el terreno de una parte de la ruta: ahí no se sabe la altura.").font(.subheadline).foregroundStyle(Tema.aviso)
            }
            ForEach(cruza) { t in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(color(t.espacio.tipo)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.espacio.nombre).font(.subheadline.weight(.semibold))
                        Text("\(t.espacio.limites) · del NM \(Int(t.desdeNm.rounded())) al \(Int(t.hastaNm.rounded()))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let d = t.espacio.dependencia { Text(d.mhz.first ?? d.distintivo).font(Tema.mono(13, .semibold)) }
                }
            }
            Text("Terreno: Terrain Tiles (SRTM y otras), orientativo y sin obstáculos.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}

/// El panel fijo de una pantalla ancha: lo elegido en el mapa, o los instrumentos y la ruta.
struct PanelLateral: View {
    @Binding var elegido: QueHay?
    let aviones: [Avion]
    let volando: Bool
    let lectura: Lectura?
    let abrir: (MapaView.Hoja) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if volando {
                ProximoPunto(abrir: {})
                Instrumentos(cuantos: 8, columnas: 4)
                ConQuienHablas().overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
            }
            if let e = elegido {
                VistaQueHay(que: e, volando: volando, lectura: lectura, abrirFicha: { abrir(.ficha($0)) }, cerrar: { elegido = nil })
            } else {
                PanelDeRuta(aviones: aviones, lectura: lectura, abrir: abrir, enPanel: true)
            }
            if volando { ControlesDeVuelo(abrir: abrir) } else {
                ResumenDeRuta(abrir: abrir).overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5) }
            }
        }
    }
}
