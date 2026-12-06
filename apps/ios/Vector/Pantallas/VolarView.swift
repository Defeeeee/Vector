import MapKit
import SwiftUI

/// Volar: grabar el vuelo con el GPS, también con el teléfono bloqueado (plan 12, 0.3.0).
struct VolarView: View {
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        Group {
            if grabador.estado != .quieto {
                PantallaDeVuelo()
            } else if let track = grabador.track, track.terminado != nil {
                VueloGrabadoView(track: track)
            } else {
                PrepararVuelo()
            }
        }
        .animation(.snappy, value: grabador.estado)
    }
}

// MARK: - Antes de salir

private struct PrepararVuelo: View {
    @EnvironmentObject var grabador: Grabador
    @EnvironmentObject var sesion: Sesion
    @State private var ruta = ""
    @State private var aviones: [Avion] = []
    @State private var avionId: String?
    @State private var compartir = false
    @State private var activos: [SeguimientoActivo] = []
    /// nil = un link nuevo para este vuelo.
    @State private var adoptar: SeguimientoActivo?
    @State private var empezando = false
    @State private var error: String?
    /// Lo que manda "Volar esta ruta" desde el Mapa.
    @AppStorage("vector.rutaParaVolar") private var rutaParaVolar = ""
    @AppStorage("vector.avionParaVolar") private var avionParaVolar = ""

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "location.north.line.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Tema.cian)
                    Text("Grabá el vuelo con el GPS del teléfono.")
                        .font(.title3.weight(.semibold))
                    Text("Sigue grabando con la pantalla bloqueada. En vuelo te dice el próximo punto, con quién hablar y si estás por entrar a un espacio aéreo, también sin señal. Al terminar te da el recorrido en GPX y los aterrizajes que vio.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Tema.tarjeta)

            Section("El vuelo") {
                TextField("Ruta, por ejemplo SADF SADM", text: $ruta)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Picker("Avión", selection: $avionId) {
                    Text("Sin elegir").tag(String?.none)
                    ForEach(aviones.filter { $0.is_simulator != true }) { a in
                        Text([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")).tag(Optional(a.id))
                    }
                }
            }
            .listRowBackground(Tema.tarjeta)

            Section {
                Toggle(isOn: $compartir) {
                    Label("Compartir el vuelo en vivo", systemImage: "dot.radiowaves.left.and.right")
                }
                .tint(Tema.cian)
                if compartir {
                    if !activos.isEmpty {
                        Picker("Link", selection: $adoptar) {
                            Text("Uno nuevo para este vuelo").tag(SeguimientoActivo?.none)
                            ForEach(activos) { a in
                                Text(a.ruta.isEmpty ? "Link abierto" : a.ruta).tag(Optional(a))
                            }
                        }
                    }
                }
            } footer: {
                if compartir {
                    Text("Te damos un link para que tu familia vea el avión en el mapa, sin cuenta. Se ve tu nombre de pila, la ruta y el tipo de avión; la matrícula, no.")
                }
            }
            .listRowBackground(Tema.tarjeta)

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal)
                }
                .listRowBackground(Tema.tarjeta)
            }

            Section {
                Button {
                    Task { await empezar() }
                } label: {
                    ZStack {
                        Label("Empezar a grabar", systemImage: "record.circle").opacity(empezando ? 0 : 1)
                        if empezando { ProgressView().tint(Tema.noche) }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .disabled(empezando)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Tema.cian)
                .foregroundStyle(Tema.noche)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text("Es ayuda VFR: lo que manda es lo que anotás del avión. El recorrido queda en tu teléfono.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Volar")
        .onAppear(perform: tomarDelMapa)
        .onChange(of: rutaParaVolar) { tomarDelMapa() }
        .task {
            activos = (try? await sesion.seguimientosActivos()) ?? []
            aviones = (try? await sesion.aviones()) ?? []
            if avionId == nil, aviones.filter({ $0.is_simulator != true }).count == 1 {
                avionId = aviones.first { $0.is_simulator != true }?.id
            }
        }
    }
}

extension PrepararVuelo {
    private func tomarDelMapa() {
        guard !rutaParaVolar.isEmpty else { return }
        ruta = rutaParaVolar
        if !avionParaVolar.isEmpty { avionId = avionParaVolar }
        rutaParaVolar = ""
        avionParaVolar = ""
    }

    private func empezar() async {
        let ruta = ruta.trimmingCharacters(in: .whitespaces)
        error = nil
        empezando = true
        defer { empezando = false }
        // Con red, contra `/api/puntos` (aerovías, fixes, coordenadas); sin red, los aeródromos del teléfono.
        let resuelta = ruta.isEmpty ? nil : await RutaEscrita.resolver(ruta, datos: DatosParaVolar.shared.datos)
        var link: Grabador.Compartido?
        if compartir {
            if let a = adoptar {
                link = .init(id: a.id, token: a.token)
            } else {
                do {
                    let c = try await sesion.crearSeguimiento(ruta: ruta.uppercased(), puntos: resuelta?.puntos ?? [], avion: aviones.first { $0.id == avionId })
                    link = .init(id: c.id, token: c.token)
                } catch {
                    self.error = "No se pudo crear el link: \(error.localizedDescription) Podés grabar sin compartir."
                    return
                }
            }
        }
        // Para no verse a sí mismo como tráfico.
        UserDefaults.standard.set(aviones.first { $0.id == avionId }?.registration, forKey: "vector.matriculaVolando")
        grabador.empezar(ruta: ruta, avionId: avionId, compartir: link, resuelta: resuelta)
    }
}

// MARK: - En vuelo

/// El modo vuelo: a pantalla completa, por encima de las pestañas (lo presenta `PrincipalView`).
/// En el teléfono, el mapa entre dos bandas; en el iPad (o una pantalla ancha) apaisado, un panel
/// fijo a la izquierda con todo a la vista, como `PantallaDeVuelo` de la web desde 1024 px.
struct PantallaDeVuelo: View {
    @EnvironmentObject var grabador: Grabador
    @AppStorage("vector.modoNoche") private var modoNoche = false
    @AppStorage("vector.mapa.carta") private var cartaElegida = ""
    @AppStorage("vector.mapa.espacios") private var verEspacios = true
    @AppStorage("vector.mapa.trafico") private var verTrafico = true
    @ObservedObject private var datos = DatosParaVolar.shared
    @EnvironmentObject var sesion: Sesion
    @State private var trafico: [Trafico.Avion] = []
    /// El mapa sigue al avión hasta que el piloto lo mueve; "Seguir" lo vuelve a enganchar.
    @State private var seguir = true
    @State private var distancia: Double = 25_000
    @State private var confirmar = false
    @State private var mas = false

    /// La estela llega hasta el avión: los puntos guardados más la última lectura.
    private var coordenadas: [CLLocationCoordinate2D] {
        var c = (grabador.track?.puntos ?? []).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        if let l = grabador.ultima { c.append(.init(latitude: l.lat, longitude: l.lon)) }
        return c
    }

    private func centrar() {
        // `MapaVector` centra solo mientras `seguir` esté prendido.
    }

    private var mapa: some View {
        MapaVector(ruta: grabador.ruta, proximo: grabador.proximo, estela: coordenadas,
                   avion: grabador.ultima.map { ($0.lat, $0.lon, $0.rumbo) },
                   trafico: verTrafico ? trafico : [],
                   carta: datos.datos?.cartas?.capas.first { $0.id == cartaElegida }, airac: datos.datos?.cartas?.airac ?? "",
                   espacios: verEspacios ? (datos.datos?.espacios ?? []) : [],
                   seguir: $seguir, distancia: $distancia)
    }

    /// El tráfico cercano cada 10 s, mientras la pantalla está a la vista (`/api/trafico`).
    private func seguirTrafico() async {
        while !Task.isCancelled {
            if verTrafico, let l = grabador.ultima {
                let r = await sesion.trafico(lat: l.lat, lon: l.lon, excluir: UserDefaults.standard.string(forKey: "vector.matriculaVolando"))
                trafico = r?.estado == "ok" ? r!.aviones : []
            } else {
                trafico = []
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    var body: some View {
        GeometryReader { geo in
            let apaisado = geo.size.width > geo.size.height && geo.size.width >= 900
            Group {
                if apaisado {
                    HStack(spacing: 0) {
                        ScrollView {
                            VStack(spacing: 10) {
                                Instrumentos(columnas: 2)
                                ProximoPunto(abrir: { mas = true })
                                Avisos()
                                ConQuienHablas()
                                CronometrosVista()
                                PanelDeAbajo(confirmar: $confirmar, mas: $mas)
                            }
                            .padding(12)
                        }
                        .frame(width: 380)
                        .background(Tema.noche)
                        ZStack(alignment: .topTrailing) {
                            mapa
                            BotonesDelMapa(seguir: $seguir, distancia: $distancia, centrar: centrar).padding(12)
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                } else {
                    ZStack(alignment: .top) {
                        mapa.ignoresSafeArea()
                        VStack(spacing: 8) {
                            Instrumentos(columnas: 4)
                            ProximoPunto(abrir: { mas = true })
                            HStack(alignment: .top, spacing: 10) {
                                VStack(spacing: 8) {
                                    Avisos()
                                    CronometrosVista()
                                }
                                Spacer(minLength: 0)
                                BotonesDelMapa(seguir: $seguir, distancia: $distancia, centrar: centrar)
                            }
                            Spacer()
                            VStack(spacing: 8) {
                                ConQuienHablas()
                                PanelDeAbajo(confirmar: $confirmar, mas: $mas)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, geo.safeAreaInsets.top > 0 ? 4 : 12)
                        .padding(.bottom, 8)
                    }
                }
            }
        }
        // Modo noche: rojo sobre negro, para no encandilarse (como `html.cabina-noche` en la web).
        .colorMultiply(modoNoche ? Color(red: 1, green: 0.32, blue: 0.28) : .white)
        .task { await seguirTrafico() }
        .sheet(isPresented: $mas) { MasEnVuelo().presentationDetents([.medium, .large]) }
        .confirmationDialog("¿Terminar el vuelo?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Terminar", role: .destructive) { grabador.terminar() }
        } message: {
            Text(grabador.compartido != nil
                 ? "Deja de grabar y el link muestra que terminó. El recorrido queda guardado para bajarlo o registrarlo."
                 : "Deja de grabar. El recorrido queda guardado para bajarlo o registrarlo.")
        }
    }
}

/// Las bandas de aviso: permiso, aterrizaje, sin GPS, espacio aéreo adelante, el link, la ruta.
private struct Avisos: View {
    @EnvironmentObject var grabador: Grabador
    @State private var avisoCerrado = false

    /// Aterrizó y está quieto hace un minuto: se ofrece terminar (como `movimientosDelTrack` en la web).
    private func aterrizo(_ ahora: Date) -> Bool {
        let m = grabador.movimientos
        guard let desde = m.enTierraDesde, m.quieto else { return false }
        return ahora.timeIntervalSince1970 * 1000 - desde > 60_000
    }

    var body: some View {
        VStack(spacing: 8) {
            if grabador.estado == .sinPermiso {
                Banda(icono: "location.slash.fill", texto: "Vector no tiene permiso de ubicación. Activalo en Ajustes → Vector → Ubicación.", color: Tema.mal)
            }
            if let a = grabador.aviso?.aviso {
                Banda(icono: "exclamationmark.triangle.fill", texto: Aviso.texto(a), color: Tema.aviso)
            }
            TimelineView(.periodic(from: .now, by: 5)) { ctx in
                if aterrizo(ctx.date) && !avisoCerrado {
                    VStack(alignment: .leading, spacing: 10) {
                        Banda(icono: "airplane.arrival", texto: "Aterrizaste. ¿Terminás el vuelo?", color: Tema.ok)
                        HStack {
                            Button("Terminar") { grabador.terminar() }
                                .buttonStyle(.borderedProminent).tint(Tema.ok).foregroundStyle(Tema.noche)
                            Button("Sigo volando") { avisoCerrado = true }
                                .buttonStyle(.bordered)
                        }
                    }
                } else if let en = grabador.ultimaEn, ctx.date.timeIntervalSince(en) > 30 {
                    Banda(icono: "antenna.radiowaves.left.and.right.slash", texto: "Sin GPS hace \(Int(ctx.date.timeIntervalSince(en))) s.", color: Tema.aviso)
                }
            }
            if let aviso = grabador.avisoCompartir {
                Banda(icono: "exclamationmark.triangle.fill", texto: aviso, color: Tema.aviso)
            }
            if !grabador.sinUbicar.isEmpty {
                Banda(icono: "mappin.slash", texto: "No ubiqué \(grabador.sinUbicar.joined(separator: ", ")): no está en la ruta del mapa.", color: .secondary)
            }
        }
    }
}

/// Hacia dónde vas: el próximo punto con distancia, rumbo, tiempo y la hora de llegada.
private struct ProximoPunto: View {
    @EnvironmentObject var grabador: Grabador
    let abrir: () -> Void

    var body: some View {
        if let p = grabador.puntoProximo, let l = grabador.ultima {
            let h = Ruta.hacia(Punto(lat: l.lat, lon: l.lon), p.punto, l.gsKt)
            let rumbo = grabador.variacionW.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT
            Button(action: abrir) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .rotationEffect(.degrees(h.rumboT - (l.rumbo ?? h.rumboT)))
                        .foregroundStyle(Tema.cian)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.codigo.contains("/") ? "Posición" : p.codigo).font(.headline)
                        Text(p.nombre).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    dato(Aviso.nmCorto(h.distanciaNm), "NM")
                    dato(String(format: "%03d", Int(rumbo.rounded()) % 360), grabador.variacionW == nil ? "°V" : "°M")
                    if let ete = h.eteMin {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(Ruta.duracionCorta(ete)).font(Tema.numero(17))
                            Text("llega \(Hora.argentina(Date.now.addingTimeInterval(ete * 60)))").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func dato(_ v: String, _ u: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(v).font(Tema.numero(17))
            Text(u).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

enum Hora {
    private static let formato: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
        return f
    }()
    /// La hora en Argentina, "15:42", pase lo que pase con el huso del teléfono.
    static func argentina(_ d: Date) -> String { formato.string(from: d) }
}

/// Con quién hablás donde estás: la torre, el control o, en clase G, quién da información.
private struct ConQuienHablas: View {
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        if let d = grabador.dependencia {
            HStack(spacing: 10) {
                Image(systemName: d.tipo == .claseG ? "antenna.radiowaves.left.and.right" : "headphones")
                    .foregroundStyle(d.tipo == .claseG ? Color.secondary : Tema.cian)
                VStack(alignment: .leading, spacing: 1) {
                    if d.mhz.isEmpty {
                        Text(d.donde).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let n = d.nota { Text(n).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    } else {
                        Text("\(d.distintivo) \(d.mhz.joined(separator: " · "))").font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(d.donde).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

/// El tramo y el tanque, si están andando.
private struct CronometrosVista: View {
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        if grabador.tramoDesde != nil || grabador.tanqueDesde != nil {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(spacing: 8) {
                    if let t = grabador.tramoDesde { chip("TRAMO", ctx.date.timeIntervalSince(t)) }
                    if let t = grabador.tanqueDesde { chip("TANQUE", ctx.date.timeIntervalSince(t)) }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func chip(_ rotulo: String, _ s: TimeInterval) -> some View {
        HStack(spacing: 6) {
            Text(rotulo).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(Reloj.texto(s)).font(Tema.numero(15))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

enum Reloj {
    /// "4:05" hasta una hora, "1:04:05" desde ahí (`reloj` de `lib/cronometros.ts`).
    static func texto(_ segundos: TimeInterval) -> String {
        let s = max(0, Int(segundos))
        let h = s / 3600, m = s % 3600 / 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s % 60) : String(format: "%d:%02d", m, s % 60)
    }
}

/// "Más": directo a, el próximo punto a mano, los cronómetros, el modo noche y el link.
private struct MasEnVuelo: View {
    @EnvironmentObject var grabador: Grabador
    @Environment(\.dismiss) private var cerrar
    @AppStorage("vector.modoNoche") private var modoNoche = false
    @AppStorage("vector.mapa.carta") private var cartaElegida = ""
    @AppStorage("vector.mapa.espacios") private var verEspacios = true
    @AppStorage("vector.mapa.trafico") private var verTrafico = true

    var body: some View {
        NavigationStack {
            List {
                if let l = grabador.ultima {
                    let aqui = Punto(lat: l.lat, lon: l.lon)
                    let resto = Array(grabador.ruta.enumerated()).filter { $0.offset >= grabador.proximo && !$0.element.codigo.contains("/") }
                    if !resto.isEmpty {
                        Section("Directo a, de la ruta") {
                            ForEach(resto, id: \.offset) { i, p in
                                filaDirecto(codigo: p.codigo, nombre: p.nombre, hacia: Ruta.hacia(aqui, p.punto, l.gsKt)) {
                                    grabador.directoA(p)
                                }
                            }
                        }
                    }
                    if let datos = DatosParaVolar.shared.datos {
                        Section("Directo a, los más cercanos") {
                            ForEach(Ruta.cercanos(aqui, datos.aerodromos)) { c in
                                let p = PuntoRuta(codigo: c.aerodromo.codigo, nombre: c.aerodromo.nombre, lat: c.aerodromo.lat, lon: c.aerodromo.lon)
                                filaDirecto(codigo: c.aerodromo.codigo, nombre: c.aerodromo.nombre, hacia: Ruta.hacia(aqui, p.punto, l.gsKt)) {
                                    grabador.directoA(p)
                                }
                            }
                        }
                    }
                } else {
                    Section { Text("Directo a aparece cuando el GPS da la posición.").foregroundStyle(.secondary) }
                }

                Section("Cronómetros") {
                    if grabador.tramoDesde == nil {
                        Button { grabador.arrancarTramo() } label: { Label("Arrancar el tramo", systemImage: "stopwatch") }
                    } else {
                        Button { grabador.arrancarTramo() } label: { Label("Reiniciar el tramo", systemImage: "arrow.counterclockwise") }
                        Button(role: .destructive) { grabador.pararTramo() } label: { Label("Parar el tramo", systemImage: "stop.circle") }
                    }
                    Button { grabador.cambieDeTanque() } label: { Label("Cambié de tanque", systemImage: "fuelpump") }
                    if grabador.tanqueDesde != nil {
                        Button(role: .destructive) { grabador.olvidarTanque() } label: { Label("Olvidar el tanque", systemImage: "xmark.circle") }
                    }
                }

                Section {
                    Picker(selection: $cartaElegida) {
                        Text("Sin carta").tag("")
                        ForEach(DatosParaVolar.shared.datos?.cartas?.capas ?? []) { c in Text(c.nombre).tag(c.id) }
                    } label: { Label("Carta del AIP", systemImage: "map") }
                    Toggle(isOn: $verEspacios) { Label("Espacios aéreos", systemImage: "square.dashed") }.tint(Tema.cian)
                    Toggle(isOn: $verTrafico) { Label("Tráfico cercano", systemImage: "airplane") }.tint(Tema.cian)
                } header: {
                    Text("El mapa")
                } footer: {
                    Text("El tráfico es el que ve ADS-B a 20 NM, con unos segundos de atraso: ayuda, no anticolisión. Sin señal no se ve.")
                }

                Section {
                    Toggle(isOn: $modoNoche) { Label("Modo noche", systemImage: "moon.fill") }
                        .tint(Tema.cian)
                } footer: {
                    Text("Rojo sobre negro, para no encandilarte de noche.")
                }

                if grabador.compartido != nil {
                    Section {
                        Button(role: .destructive) { grabador.dejarDeCompartir() } label: {
                            Label("Dejar de compartir", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                }

                Section {
                    EmptyView()
                } footer: {
                    Text("Es ayuda VFR con el GPS del teléfono: no es una autorización ni reemplaza la carta. La altura es la del GPS, no la del altímetro.")
                }
            }
            .navigationTitle("En vuelo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } }
        }
    }

    private func filaDirecto(codigo: String, nombre: String, hacia h: Ruta.Hacia, accion: @escaping () -> Void) -> some View {
        Button {
            accion()
            cerrar()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(codigo).font(.headline).foregroundStyle(.primary)
                    Text(nombre).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                let rumbo = grabador.variacionW.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT
                Text("\(Aviso.nmCorto(h.distanciaNm)) NM · \(String(format: "%03d", Int(rumbo.rounded()) % 360))\(grabador.variacionW == nil ? "°V" : "°M")")
                    .font(Tema.numero(15))
                    .foregroundStyle(.primary)
            }
        }
    }
}

/// Seguir al avión y el zoom, debajo de los instrumentos: no se pisan con la barra de estado.
private struct BotonesDelMapa: View {
    @Binding var seguir: Bool
    @Binding var distancia: Double
    let centrar: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            boton(seguir ? "location.fill" : "location", activo: seguir) { seguir = true; centrar() }
            Divider().frame(width: 30)
            boton("plus") { distancia = max(2_000, distancia / 2); centrar() }
            Divider().frame(width: 30)
            boton("minus") { distancia = min(400_000, distancia * 2); centrar() }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func boton(_ icono: String, activo: Bool = false, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: icono)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(activo ? Tema.cian : .primary)
                .frame(width: 46, height: 46)
        }
    }
}

/// Abajo: con quién se comparte, "Más" y Terminar.
private struct PanelDeAbajo: View {
    @EnvironmentObject var grabador: Grabador
    @Binding var confirmar: Bool
    @Binding var mas: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let c = grabador.compartido {
                ShareLink(item: c.url) {
                    HStack(spacing: 10) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .foregroundStyle(Tema.cian)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(grabador.mirando == 1 ? "1 te está mirando" : grabador.mirando > 1 ? "\(grabador.mirando) te están mirando" : "Compartiendo")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("Mandar el link")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Label("Graba con el teléfono bloqueado", systemImage: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { mas = true } label: {
                Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Más")
            Button(role: .destructive) { confirmar = true } label: {
                Text("Terminar").font(.headline).padding(.horizontal, 6).frame(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Tema.mal)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// GS, derrota, altitud y el tiempo desde que empezó a grabar.
private struct Instrumentos: View {
    @EnvironmentObject var grabador: Grabador
    var columnas = 4

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columnas), spacing: 12) {
                celda("GS", gs, "kt")
                celda("TRK", trk, "°")
                celda("ALT", alt, "ft")
                celda("TIEMPO", tiempo(ctx.date), nil)
            }
        }
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .topLeading) {
            Circle().fill(Tema.mal).frame(width: 8, height: 8).padding(10)
                .opacity(grabador.estado == .grabando ? 1 : 0)
        }
    }

    private var gs: String {
        guard let v = grabador.ultima?.gsKt else { return "—" }
        return String(Int(v.rounded()))
    }

    private var trk: String {
        guard let v = grabador.ultima?.rumbo else { return "—" }
        return String(format: "%03d", Int(v.rounded()) % 360)
    }

    private var alt: String {
        guard let v = grabador.ultima?.altitudFt else { return "—" }
        return Formato.entero(Int((v / 10).rounded()) * 10)
    }

    private func tiempo(_ ahora: Date) -> String {
        guard let inicio = grabador.track?.inicio else { return "—" }
        let s = max(0, Int(ahora.timeIntervalSince1970 - inicio / 1000))
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    private func celda(_ rotulo: String, _ valor: String, _ unidad: String?) -> some View {
        VStack(spacing: 2) {
            Text(rotulo).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(valor).font(Tema.numero(columnas == 2 ? 30 : 24)).lineLimit(1).minimumScaleFactor(0.6)
                if let unidad { Text(unidad).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct Banda: View {
    let icono: String
    let texto: String
    let color: Color

    var body: some View {
        Label(texto, systemImage: icono)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Después

private struct VueloGrabadoView: View {
    @EnvironmentObject var grabador: Grabador
    let track: TrackVuelo
    @State private var confirmarBorrar = false
    @State private var registrar = false

    var body: some View {
        let r = Track.resumen(track.puntos)
        let m = Track.movimientos(track.puntos)
        List {
            Section {
                Map(initialPosition: .automatic, interactionModes: []) {
                    MapPolyline(coordinates: track.puntos.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                        .stroke(Tema.cian, lineWidth: 4)
                }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                .frame(height: 220)
                .listRowInsets(EdgeInsets())
            }

            Section {
                LabeledContent("Ruta", value: track.ruta.isEmpty ? "—" : track.ruta)
                LabeledContent("Fecha", value: Track.fechaArgentina(track.inicio))
                LabeledContent("Tiempo grabado", value: "\(Int(r.minutos.rounded())) min")
                LabeledContent("Distancia", value: "\(Formato.horas(r.distanciaNm)) NM")
                if let a = r.altitudMaxFt { LabeledContent("Altitud máxima (GPS)", value: "\(Formato.entero(Int(a.rounded()))) ft") }
                LabeledContent("Despegues", value: "\(m.despegues.count)")
                LabeledContent("Aterrizajes", value: "\(m.aterrizajes.count)")
            } header: {
                Text("Lo que grabó el GPS")
            } footer: {
                Text("Los horarios del libro van con los del avión, no con estos.")
            }
            .listRowBackground(Tema.tarjeta)

            Section {
                Button { registrar = true } label: { Label("Registrar el vuelo", systemImage: "square.and.pencil") }
                if let gpx = grabador.archivoGpx() {
                    ShareLink(item: gpx) { Label("Compartir el GPX", systemImage: "square.and.arrow.up") }
                }
                Button { grabador.empezar(ruta: track.ruta, avionId: track.avionId) } label: {
                    Label("Seguir grabando", systemImage: "record.circle")
                }
                .disabled(!Track.sigue(track, ahora: Grabador.ahoraMs))
            }
            .listRowBackground(Tema.tarjeta)

            Section {
                Button("Borrar el vuelo grabado", role: .destructive) { confirmarBorrar = true }
            }
            .listRowBackground(Tema.tarjeta)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Vuelo grabado")
        .sheet(isPresented: $registrar) {
            NavigationStack { RegistrarVueloView(modo: .nuevo(grabador.prellenado())) }
        }
        .confirmationDialog("¿Borrar el vuelo grabado?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { grabador.descartar() }
        } message: {
            Text("Se borra del teléfono. Si no lo bajaste ni lo registraste, se pierde.")
        }
    }
}
