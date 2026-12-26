import CoreLocation
import SwiftUI

/// El Mapa: una sola pantalla para preparar y para volar (rehecho en la 0.12 con el flujo de un EFB).
///
/// - Arriba, **la barra**: Menú (no hay pestañas abajo), Capas, Ruta, Buscar, Norte o Derrota, Seguir. Igual en el teléfono y en el iPad.
/// - Capas y Ruta **bajan de la barra** y se quedan abiertas mientras se usa el mapa.
/// - Lo que se toca en el mapa abre su ficha: al costado en una pantalla ancha, en una hoja en el teléfono.
/// - Abajo, lo que hace falta ahora: los totales y Volar, o los instrumentos.
struct MapaView: View {
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var grabador: Grabador
    @EnvironmentObject var navegacion: Navegacion
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var prep = Preparacion.shared
    @ObservedObject private var capas = CapasMapa.shared
    @ObservedObject private var tiempo = TiempoEnElMapa.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @StateObject private var aqui = UbicacionMientrasSeVe()
    @AppStorage("vector.mapa.derrotaArriba") private var derrotaArriba = false
    @AppStorage(Cabina.clave) private var cabina = false
    @AppStorage("vector.modoNoche") private var modoNoche = false

    /// Lo que baja de la barra.
    enum Ventana { case capas, ruta }

    enum Hoja: Identifiable {
        case buscar, volar, enVuelo, grabado, cercanos, vuelos, ajustes
        case lugar(QueHay)
        case ficha(String)
        /// El peso y balanceo del avión con lo que quema la ruta, y el plan de EANA armado desde ella.
        case peso(String, Double?)
        case plan(PlanParaEditar)
        case planGuardado(String)
        /// La escuela (0.16).
        case examen, revisiones, mandarARevisar
        case revision(String)
        var id: String {
            switch self {
            case .buscar: "buscar"
            case .volar: "volar"
            case .enVuelo: "enVuelo"
            case .grabado: "grabado"
            case .cercanos: "cercanos"
            case .vuelos: "vuelos"
            case .ajustes: "ajustes"
            // Tocar otro punto cambia lo de adentro de la hoja: no la cierra y la abre de nuevo.
            case .lugar: "lugar"
            case .ficha(let c): "ficha-\(c)"
            case .peso: "peso"
            case .plan(let p): "plan-\(p.id)"
            case .planGuardado(let id): "plan-guardado-\(id)"
            case .examen: "examen"
            case .revisiones: "revisiones"
            case .mandarARevisar: "mandarARevisar"
            case .revision(let id): "revision-\(id)"
            }
        }
    }

    @State private var hoja: Hoja?
    @ObservedObject private var ayudas = AyudasDeVuelo.shared
    @ObservedObject private var revisiones = Revisiones.shared
    @Environment(\.scenePhase) private var fase
    @State private var acercar: MapaVector.Acercar?
    /// El ancho de ahora, para lo que corre después de dibujar (el cierre de una hoja).
    @State private var esAncha = false
    @State private var ventana: Ventana?
    @State private var solapa = VentanaDeRuta.Solapa.editar
    @State private var altoVentana: CGFloat = 0
    @State private var elegido: QueHay?
    @State private var seguir = false
    /// Mirando otro lugar en vuelo: al cerrarlo, el mapa vuelve al avión.
    @State private var seguiaAntes = false
    @State private var distancia: Double = 90_000
    @State private var aviones: [Avion] = []
    @State private var trafico: [Trafico.Avion] = []
    @State private var altoArriba: CGFloat = 0
    @State private var altoAbajo: CGFloat = 0

    private var volando: Bool { grabador.estado != .quieto }
    private var lectura: Lectura? { volando ? grabador.ultima : aqui.lectura }
    private var avion: Avion? { aviones.first { $0.id == activa.avionId } }

    private var estela: [CLLocationCoordinate2D] {
        guard volando else { return [] }
        var c = (grabador.track?.puntos ?? []).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        if let l = grabador.ultima { c.append(.init(latitude: l.lat, longitude: l.lon)) }
        return c
    }

    var body: some View {
        GeometryReader { geo in
            let ancha = geo.size.width >= 700
            // Con poco alto (el teléfono acostado) las bandas no dejaban mapa: van al costado.
            let costado = volando && (geo.size.height < 500 || (cabina && ancha))
            let panel = costado ? Cabina.anchoPanel : 0
            ZStack(alignment: .top) {
                mapa(ancha: ancha, alto: geo.size.height, panel: panel == 0 ? 0 : panel + geo.safeAreaInsets.leading).ignoresSafeArea()
                HStack(spacing: 0) {
                if costado {
                    PanelDeVuelo(abrir: { hoja = $0 }, verRuta: { solapa = .navlog; ventana = .ruta }, alto: geo.size.height)
                        .frame(width: panel)
                        .background { fondoDeBanda.ignoresSafeArea() }
                        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.12)).frame(width: 0.5).ignoresSafeArea() }
                }
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        if !(volando && cabina) {
                            BarraDelMapa(ventana: $ventana, seguir: $seguir, derrotaArriba: $derrotaArriba, hayPosicion: lectura != nil, ancha: ancha && !costado, volando: volando,
                                         buscar: { hoja = .buscar }, cercanos: { hoja = .cercanos },
                                         vuelos: { hoja = .vuelos }, ajustes: { hoja = .ajustes },
                                         revisiones: { hoja = .revisiones }, examen: { hoja = .examen })
                        }
                        if !volando { TirasDeVista().overlay(alignment: .top) { linea } }
                        if volando, !costado {
                            if cabina { ProximoGrande(abrir: { solapa = .navlog; ventana = .ruta }) }
                            else { ProximoPunto(abrir: { solapa = .navlog; ventana = .ruta }).overlay(alignment: .top) { linea } }
                        }
                        AvisosDeVuelo(volando: volando)
                        if let r = revision, r.sinCorregir > 0 { BandaDeRevision(revision: r) { hoja = .revision(r.id) } }
                    }
                    .background(alignment: .top) { fondoDeBanda.ignoresSafeArea(edges: costado ? [.top, .trailing] : .top) }
                    .overlay(alignment: .bottom) { linea }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { altoArriba = $0 }
                    HStack(alignment: .top, spacing: 0) {
                        if let v = ventana {
                            laVentana(v, ancha: ancha, alto: geo.size.height + (ancha ? 0 : geo.safeAreaInsets.top + geo.safeAreaInsets.bottom))
                                .frame(width: ancha ? Self.anchoVentana : nil)
                                .overlay(alignment: .trailing) { if ancha { Rectangle().fill(Color.white.opacity(0.12)).frame(width: 0.5) } }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { altoVentana = $0 }
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                        if ancha, let e = elegido {
                            VistaQueHay(que: e, volando: volando, lectura: lectura, abrirFicha: { hoja = .ficha($0) }, verCircuito: verCircuito, cerrar: { elegido = nil })
                                .frame(width: Self.anchoFicha)
                                .background(Tema.noche.opacity(0.96))
                                .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.12)).frame(width: 0.5) }
                                .transition(.move(edge: .trailing))
                        }
                    }
                    .clipped()
                    .frame(maxHeight: .infinity, alignment: .top)
                    if !costado {
                        BandaDeAbajo(volando: volando, ancha: ancha, avion: avion, abrir: { hoja = $0 }, verRuta: { solapa = volando ? .navlog : .plan; ventana = .ruta })
                            .background { fondoDeBanda.ignoresSafeArea(edges: [.bottom, .horizontal]) }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { altoAbajo = $0 }
                    }
                }
                }
                .onChange(of: costado) { if costado { altoAbajo = 0 } }
            }
            .sheet(item: $hoja, onDismiss: { if case .lugar = hoja {} else if !esAncha { elegido = nil } }) { h in contenido(h) }
            .onChange(of: elegido) { antes, ahora in
                if antes == nil { seguiaAntes = seguir }
                if ahora == nil, volando, seguiaAntes { seguir = true }
                // En una pantalla ancha va al costado; en el teléfono, en una hoja, y la ventana le deja el lugar.
                guard !ancha else { return }
                if let e = elegido { ventana = nil; hoja = .lugar(e) } else if case .lugar = hoja { hoja = nil }
            }
            // Al girar o achicar la ventana, la ficha pasa de un lugar al otro: nunca en los dos.
            .onChange(of: ancha, initial: true) {
                esAncha = ancha
                if ancha { if case .lugar = hoja { hoja = nil } } else if let e = elegido { ventana = nil; hoja = .lugar(e) }
            }
        }
        // El teclado del editor tapa la banda de abajo, no la empuja.
        .ignoresSafeArea(.keyboard)
        .background(Tema.noche)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(ModoNoche())
        .onAppear { aqui.prender(); UIApplication.shared.isIdleTimerDisabled = volando; Orientacion.permitir(.allButUpsideDown) }
        .onDisappear { aqui.apagar(); UIApplication.shared.isIdleTimerDisabled = false; Orientacion.permitir(.portrait) }
        .onChange(of: volando) {
            UIApplication.shared.isIdleTimerDisabled = volando
            hoja = nil
            ventana = nil
            capas.elegir(volando ? .volar : .planificar)
            if volando { seguir = true; distancia = min(distancia, 60_000) } else {
                seguir = false
                if grabador.track?.terminado != nil { hoja = .grabado }
            }
        }
        .task { await alAbrir() }
        .task { while !Task.isCancelled { await tiempo.actualizar(); try? await Task.sleep(for: .seconds(120)) } }
        .task { await seguirTrafico() }
        .task(id: fase) { if fase == .active, !volando { await revisiones.cargar(sesion) } }
        .task(id: volando) {
            while volando, !Task.isCancelled {
                if capas.visibles.contains(.planeo) { await ayudas.calcularPlaneo(grabador.ultima, avionId: activa.avionId, viento: grabador.vientoDelPlan) }
                try? await Task.sleep(for: .seconds(5))
            }
            ayudas.olvidarPlaneo()
        }
        .task(id: ParaElPlan(entrada: prep.entrada(activa), aviones: aviones.count, volando: volando)) { await calcularPlan() }
        .onChange(of: navegacion.rutaParaMapa) { Task { await abrirPendiente() } }
        .onChange(of: navegacion.pedirVolar) { atenderVolar() }
    }

    /// En cabina, negro entero: con sol, el gris translúcido se lava.
    private var fondoDeBanda: Color { volando && cabina ? .black : Tema.noche.opacity(0.94) }

    private static let fichaBaja = PresentationDetent.height(330)
    @State private var alturaDeFicha = MapaView.fichaBaja
    private static let anchoVentana: CGFloat = 440
    private static let anchoFicha: CGFloat = 350
    private var linea: some View { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5) }

    @ViewBuilder
    private func laVentana(_ v: Ventana, ancha: Bool, alto: CGFloat) -> some View {
        // En el teléfono deja ver el mapa abajo; en la ancha, hasta la banda de abajo.
        let maximo = ancha ? max(200, alto - altoArriba) : max(200, solapa == .plan && v == .ruta ? alto - altoArriba - altoAbajo : (alto - altoAbajo) * 0.62)
        switch v {
        case .capas: MenuDeCapas(altoMaximo: maximo, volando: volando, abrirAjustes: { hoja = .ajustes }).background(Tema.noche.opacity(0.96))
        case .ruta:
            VentanaDeRuta(solapa: $solapa, aviones: aviones, volando: volando, lectura: lectura, altoMaximo: maximo, tocar: elegir) {
                withAnimation(.snappy(duration: 0.22)) { ventana = nil }
            } abrir: { hoja = $0 }
        }
    }

    private func mapa(ancha: Bool, alto: CGFloat, panel: CGFloat) -> some View {
        MapaVector(
            ruta: activa.puntos, proximo: volando ? grabador.proximo : nil, estela: estela, avion: lectura,
            trafico: capas.visibles.contains(.trafico) ? trafico : [],
            datos: datos.datos, catalogo: datos.catalogo, capas: capas.visibles, opacidad: capas.opacidades,
            // En cabina, de día, el fondo claro: es lo que se lee con sol.
            fondo: volando && cabina && !modoNoche && capas.fondo == .oscuro ? .claro : capas.fondo,
            metar: tiempo.estaciones, elegido: elegido?.punto, derrotaArriba: derrotaArriba,
            seguir: $seguir, distancia: $distancia, encuadre: activa.encuadre,
            tapado: .init(top: altoArriba + (!ancha && ventana != nil ? min(altoVentana, alto * 0.5) : 0), left: panel + (ancha && ventana != nil ? Self.anchoVentana : 0),
                          bottom: altoAbajo, right: ancha && elegido != nil ? Self.anchoFicha : 0),
            hojaAbajo: ancha ? 0 : 340,
            altitudFt: volando ? lectura?.altitudFt : activa.altitudFt,
            velocidadKt: volando ? lectura?.gsKt : avion?.cruise_tas_kt,
            circuito: piernas, planeo: volando && capas.visibles.contains(.planeo) ? ayudas.alcance : nil, bajar: volando ? grabador.puntoDeBajada : nil, notas: notas, acercar: acercar,
            alTocar: { lugares, punto, apretado in
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                if !apretado, let r = revision, tocaNota(punto, lugares) { hoja = .revision(r.id); return }
                // Un toque en el vacío cierra lo abierto; mantener apretado siempre muestra qué hay.
                if lugares.isEmpty && !apretado { elegido = nil } else { elegido = QueHay(lugares: lugares, punto: lugares.first?.punto ?? punto) }
            },
            alMover: { arrastre, p in
                activa.editar { r in
                    arrastre.esPunto ? r.reemplazar(arrastre.indice, por: p) : r.insertar(p, despuesDe: arrastre.indice)
                }
            }
        )
    }

    /// La que se mandó con esta ruta. En vuelo no: ahí el mapa es para volar.
    private var revision: RevisionNav? { volando ? nil : revisiones.deLaRuta(activa.puntos) }
    private var notas: [NotaEnElMapa] {
        (revision?.comentarios ?? []).enumerated().compactMap { n, c in c.punto.map { .init(numero: n + 1, punto: $0, resuelta: c.resuelto_at != nil) } }
    }
    /// Un dedo cerca de un comentario, y no más cerca de un aeródromo.
    private func tocaNota(_ p: Punto, _ lugares: [Lugar]) -> Bool {
        guard let d = notas.map({ Nav.distanciaNm($0.punto, p) }).min(), d < distancia / 1852 * 0.03 else { return false }
        return lugares.first.map { Nav.distanciaNm($0.punto, p) > d } ?? true
    }

    /// Pone en el mapa la ruta que se mandó, si no es la que está, y se acerca al comentario.
    private func verRevision(_ r: RevisionNav, _ p: Punto?) {
        hoja = nil
        ventana = nil
        Task {
            if revisiones.deLaRuta(activa.puntos)?.id != r.id { activa.poner(r.datos.puntos.map { .init(codigo: $0.codigo, nombre: $0.nombre, lat: $0.lat, lon: $0.lon) }) }
            if let p { try? await Task.sleep(for: .milliseconds(500)); acercar = .init(punto: p, n: (acercar?.n ?? 0) + 1) } else { activa.encuadrar() }
        }
    }

    /// El circuito del aeródromo elegido o, llegando, el del destino.
    private var piernas: [Circuito.Pierna] {
        guard capas.visibles.contains(.circuito) else { return [] }
        var a = elegido?.lugares.first.flatMap { $0.clase == .aerodromo ? datos.aerodromo($0.codigo) : nil }
        if a == nil, volando, let l = lectura, let d = activa.puntos.last, Nav.distanciaNm(Punto(lat: l.lat, lon: l.lon), d.punto) < 12 { a = datos.aerodromo(d.codigo) }
        return a.flatMap { x in ayudas.circuito(x)?.piernas(x) } ?? []
    }

    private func verCircuito(_ p: Punto) {
        if !capas.visibles.contains(.circuito) { capas.visibles.insert(.circuito) }
        seguiaAntes = seguir || seguiaAntes
        acercar = .init(punto: p, n: (acercar?.n ?? 0) + 1)
    }

    private func elegir(_ p: PuntoRuta) {
        let l = datos.catalogo.lugares.first { Nav.distanciaNm($0.punto, p.punto) < 0.3 && $0.codigo == p.codigo }
        elegido = QueHay(lugares: [l ?? Lugar(clase: .coordenada, codigo: p.codigo, nombre: p.nombre, lat: p.lat, lon: p.lon)], punto: p.punto)
    }

    @ViewBuilder
    private func contenido(_ h: Hoja) -> some View {
        Group {
            switch h {
            case .buscar:
                BuscarEnElMapa(volando: volando, lectura: lectura, elegir: { l in
                    hoja = nil
                    elegido = QueHay(lugares: [l], punto: l.punto)
                })
            case .cercanos:
                MasCercano(lectura: lectura, volando: volando, ver: { l in elegido = QueHay(lugares: [l], punto: l.punto) })
                    .presentationDetents([.medium, .large])
            case .volar: EmpezarVuelo(aviones: aviones)
            case .vuelos: NavigationStack { VuelosGrabadosView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { hoja = nil } } } }.presentationSizing(.page)
            case .ajustes: NavigationStack { AjustesDeNavegacion(avionId: activa.avionId, nombre: avion?.registration).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { hoja = nil } } } }
            case .enVuelo: MasEnVuelo(avion: avion).presentationDetents([.medium, .large])
            case .grabado: NavigationStack { VueloGrabadoView() }.presentationSizing(.page)
            case .lugar(let q):
                VistaQueHay(que: q, volando: volando, lectura: lectura, abrirFicha: { hoja = .ficha($0) }, verCircuito: { verCircuito($0); alturaDeFicha = Self.fichaBaja }, cerrar: { elegido = nil })
                    .presentationDetents([Self.fichaBaja, .large], selection: $alturaDeFicha).presentationBackgroundInteraction(.enabled(upThrough: .height(330)))
            case .peso(let id, let quemado):
                NavigationStack {
                    PesoBalanceoView(avion: id, quemado: quemado).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Listo") { hoja = nil } } }
                }
                .presentationSizing(.page)
            case .plan(let p):
                // Al terminar, el plan guardado: ahí se presenta.
                NavigationStack { PlanEditorView(plan: p, alTerminar: { id in Task { try? await Task.sleep(for: .milliseconds(600)); hoja = .planGuardado(id) } }) }.presentationSizing(.page)
            case .planGuardado(let id):
                NavigationStack { PlanView(id: id, titulo: "Plan de vuelo").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Listo") { hoja = nil } } } }.presentationSizing(.page)
            case .examen: NavigationStack { ExamenView(avion: avion, cerca: lectura.map { Punto(lat: $0.lat, lon: $0.lon) }).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { hoja = nil } } } }.presentationSizing(.page)
            case .revisiones: NavigationStack { RevisionesView { hoja = .revision($0.id) }.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { hoja = nil } } } }.presentationSizing(.page)
            case .mandarARevisar: NavigationStack { MandarARevisar(avion: avion) { hoja = .revision($0.id) }.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { hoja = nil } } } }.presentationSizing(.page)
            case .revision(let id): NavigationStack { RevisionView(id: id, avion: avion, verEnElMapa: verRevision).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { hoja = nil } } } }.presentationSizing(.page)
            case .ficha(let icao):
                NavigationStack {
                    AerodromoView(icao: icao).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { hoja = nil } } }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(Tema.noche)
        .modifier(ModoNoche())
        .preferredColorScheme(.dark)
    }

    private func alAbrir() async {
        activa.grabador = grabador
        activa.adoptarDelGrabador()
        if volando { seguir = true; if capas.vista == .planificar { capas.elegir(.volar) } }
        await abrirPendiente()
        #if DEBUG
        // Para las capturas con `simctl`: VECTOR_MAPA_RUTA="SADF SAAK", VECTOR_MAPA_HOJA=capas.
        if let r = Config.desarrollo("VECTOR_MAPA_RUTA"), activa.ruta.texto != r { await activa.escribir(r) }
        if let a = Config.desarrollo("VECTOR_MAPA_AVION") { activa.avionId = a }
        if let a = Config.desarrollo("VECTOR_MAPA_ALTERNATIVA") { activa.alternativa = a }
        switch Config.desarrollo("VECTOR_MAPA_HOJA") {
        case "capas": ventana = .capas
        case "ruta": ventana = .ruta
        case "navlog": solapa = .navlog; ventana = .ruta
        case "plan": solapa = .plan; ventana = .ruta
        case "perfil": solapa = .perfil; ventana = .ruta
        case "buscar": hoja = .buscar
        case "volar": hoja = .volar
        case "enVuelo": hoja = .enVuelo
        case "cercanos": hoja = .cercanos
        case "vuelos": hoja = .vuelos
        case "ajustes": hoja = .ajustes
        case "grabado": hoja = .grabado
        case "examen": hoja = .examen
        case "revisiones": hoja = .revisiones
        case "mandar": hoja = .mandarARevisar
        case "revision": await revisiones.cargar(sesion); if let r = revision { hoja = .revision(r.id) }
        case let t? where t.hasPrefix("circuito:"):
            if let l = datos.catalogo.buscar(String(t.dropFirst(9))).first { elegido = QueHay(lugares: [l], punto: l.punto); if esAncha { ventana = nil }; try? await Task.sleep(for: .seconds(2)); verCircuito(l.punto) }
        case "nada": break
        case let t?: if let l = datos.catalogo.buscar(t).first { elegido = QueHay(lugares: [l], punto: l.punto) }
        default: break
        }
        #endif
        if !activa.ruta.vacia && !volando { activa.encuadrar() }
        atenderVolar()
        if let a = try? await sesion.aviones() {
            aviones = a.filter { $0.is_simulator != true }
            if activa.avionId == nil || !aviones.contains(where: { $0.id == activa.avionId }), aviones.count == 1 { activa.avionId = aviones[0].id }
        }
    }

    private struct ParaElPlan: Equatable { var entrada: Preparacion.Entrada; var aviones: Int; var volando: Bool }

    /// El plan se calcula solo cuando la ruta, el avión, la hora o la carga se quedan quietos, y se refresca cada
    /// quince minutos. En vuelo no: ahí el tiempo sale de la GS. Los vientos del NavLog son los del plan, y si falta
    /// el de un tramo no se suma: el total mezclaría los que tienen y los que no.
    private func calcularPlan() async {
        guard !volando, activa.puntos.count > 1 else { return }
        let e = prep.entrada(activa)
        if prep.vieja(e) {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await prep.calcular(e, sesion: sesion)
        }
        guard !Task.isCancelled, let v = prep.vigente(e)?.vientos, v.count == e.puntos.count - 1, v.allSatisfy({ $0 != nil }) else { return }
        activa.vientos = v
    }

    /// "Abrir en el Mapa" desde un plan de vuelo: la ruta y el avión del plan.
    private func abrirPendiente() async {
        guard let r = navegacion.rutaParaMapa else { return }
        navegacion.rutaParaMapa = nil
        if let a = r.avionId { activa.avionId = a }
        await activa.escribir(r.ruta)
    }

    /// El atajo de Siri, el control o el widget "Volar".
    private func atenderVolar() {
        guard navegacion.pedirVolar else { return }
        navegacion.pedirVolar = false
        if !volando { hoja = .volar }
    }

    /// El tráfico cercano cada 10 s, con la pantalla a la vista (`/api/trafico`).
    private func seguirTrafico() async {
        while !Task.isCancelled {
            if capas.visibles.contains(.trafico), let l = lectura {
                let r = await sesion.trafico(lat: l.lat, lon: l.lon, excluir: UserDefaults.standard.string(forKey: "vector.matriculaVolando"))
                trafico = r?.estado == "ok" ? r!.aviones : []
            } else {
                trafico = []
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }
}

/// Rojo sobre negro, para no encandilarse (como `html.cabina-noche` en la web).
struct ModoNoche: ViewModifier {
    @AppStorage("vector.modoNoche") private var prendido = false
    func body(content: Content) -> some View {
        content.colorMultiply(prendido ? Color(red: 1, green: 0.32, blue: 0.28) : .white)
    }
}

/// Dónde está el teléfono, **sólo mientras el Mapa está a la vista y la app adelante**: sin sesión
/// de fondo, y se apaga al cambiar de pestaña. Grabando, la posición es la del `Grabador`.
@MainActor
final class UbicacionMientrasSeVe: ObservableObject {
    @Published private(set) var lectura: Lectura?
    private var tarea: Task<Void, Never>?

    func prender() {
        guard tarea == nil else { return }
        tarea = Task { [weak self] in
            do {
                for try await u in CLLocationUpdate.liveUpdates() {
                    guard let self, !Task.isCancelled else { break }
                    if let l = u.location, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 500 {
                        self.lectura = Lectura(lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                                               altitudFt: l.verticalAccuracy >= 0 ? l.altitude * 3.28084 : nil,
                                               gsKt: l.speed >= 0 ? l.speed * 1.943844 : nil,
                                               precisionM: l.horizontalAccuracy, rumbo: l.course >= 0 ? l.course : nil)
                    }
                }
            } catch {}
        }
    }

    func apagar() {
        tarea?.cancel()
        tarea = nil
    }
}
