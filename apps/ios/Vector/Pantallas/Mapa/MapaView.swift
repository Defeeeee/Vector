import CoreLocation
import SwiftUI

/// El Mapa (rehecho en la 0.11): una sola pantalla para preparar y para volar. El mapa ocupa todo; arriba,
/// una banda con la ruta; abajo, lo que hace falta ahora (Volar, o los instrumentos en vuelo). En una
/// pantalla ancha (iPad apaisado) la ruta y los instrumentos van en un panel fijo a la izquierda.
///
/// La ruta se cambia igual en tierra y en el aire: tocando un punto, arrastrando la línea, desde la lista o
/// escribiéndola (`RutaActiva`).
struct MapaView: View {
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var grabador: Grabador
    @EnvironmentObject var navegacion: Navegacion
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var capas = CapasMapa.shared
    @ObservedObject private var tiempo = TiempoEnElMapa.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @StateObject private var aqui = UbicacionMientrasSeVe()
    @AppStorage("vector.mapa.derrotaArriba") private var derrotaArriba = false
    @AppStorage("vector.mapa.panel") private var conPanel = true

    enum Hoja: Identifiable {
        case capas, ruta, buscar, volar, enVuelo, grabado
        case lugar(QueHay)
        case ficha(String)
        var id: String {
            switch self {
            case .capas: "capas"
            case .ruta: "ruta"
            case .buscar: "buscar"
            case .volar: "volar"
            case .enVuelo: "enVuelo"
            case .grabado: "grabado"
            // Tocar otro punto cambia lo de adentro de la hoja: no la cierra y la abre de nuevo.
            case .lugar: "lugar"
            case .ficha(let c): "ficha-\(c)"
            }
        }
    }

    @State private var hoja: Hoja?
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
            let ancha = geo.size.width >= 1000 || (geo.size.width > geo.size.height && geo.size.width >= 800)
            let panel = ancha && conPanel
            HStack(spacing: 0) {
                if panel {
                    PanelLateral(elegido: $elegido, aviones: aviones, volando: volando, lectura: lectura, abrir: { hoja = $0 })
                        .frame(width: 372)
                        .background(Tema.noche)
                        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.12)).frame(width: 0.5) }
                }
                ZStack(alignment: .top) {
                    mapa(panel: panel).ignoresSafeArea(edges: panel ? .bottom : .all)
                    VStack(spacing: 0) {
                        VStack(spacing: 0) {
                            if !panel {
                                BandaDeArriba(volando: volando, lectura: lectura, avion: avion, abrir: { hoja = $0 }, tocar: elegir)
                            }
                            AvisosDeVuelo(volando: volando)
                        }
                        .background(alignment: .top) { if !panel { Tema.noche.opacity(0.92).ignoresSafeArea(edges: .top) } }
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { altoArriba = $0 }
                        HStack {
                            Spacer()
                            BotonesDelMapa(seguir: $seguir, distancia: $distancia, derrotaArriba: $derrotaArriba, hayPosicion: lectura != nil,
                                           conPanel: ancha ? $conPanel : nil, capas: { hoja = .capas })
                        }
                        .padding(.top, 10)
                        Spacer(minLength: 0)
                        if !panel {
                            BandaDeAbajo(volando: volando, lectura: lectura, abrir: { hoja = $0 })
                                .background { Tema.noche.opacity(0.92).ignoresSafeArea(edges: .bottom) }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { altoAbajo = $0 }
                        }
                    }
                }
            }
            // En vuelo el teléfono deja todo el lugar al mapa; Planes y Aeródromos quedan en "Más".
            .toolbar(volando && !panel ? .hidden : .visible, for: .tabBar)
            .sheet(item: $hoja, onDismiss: { if case .lugar = hoja {} else { elegido = nil } }) { h in contenido(h, panel: panel) }
            .onChange(of: elegido) { antes, ahora in
                if antes == nil { seguiaAntes = seguir }
                if ahora == nil, volando, seguiaAntes { seguir = true }
                // En el teléfono lo elegido va en una hoja; con panel, en el panel.
                guard !panel else { return }
                if let e = elegido { hoja = .lugar(e) } else if case .lugar = hoja { hoja = nil }
            }
        }
        .background(Tema.noche)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(ModoNoche())
        .onAppear { aqui.prender(); UIApplication.shared.isIdleTimerDisabled = volando }
        .onDisappear { aqui.apagar(); UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: volando) {
            UIApplication.shared.isIdleTimerDisabled = volando
            hoja = nil
            if volando { seguir = true; distancia = min(distancia, 60_000) } else {
                seguir = false
                if grabador.track?.terminado != nil { hoja = .grabado }
            }
        }
        .task { await alAbrir() }
        .task { while !Task.isCancelled { await tiempo.actualizar(); try? await Task.sleep(for: .seconds(120)) } }
        .task { await seguirTrafico() }
        .onChange(of: navegacion.rutaParaMapa) { Task { await abrirPendiente() } }
        .onChange(of: navegacion.pedirVolar) { atenderVolar() }
    }

    private func mapa(panel: Bool) -> some View {
        MapaVector(
            ruta: activa.puntos, proximo: volando ? grabador.proximo : nil, estela: estela, avion: lectura,
            trafico: capas.visibles.contains(.trafico) ? trafico : [],
            datos: datos.datos, catalogo: datos.catalogo, capas: capas.visibles, opacidad: capas.opacidades, fondo: capas.fondo,
            metar: tiempo.estaciones, elegido: elegido?.punto, derrotaArriba: derrotaArriba,
            seguir: $seguir, distancia: $distancia, encuadre: activa.encuadre,
            tapado: panel ? .init(top: 20, left: 0, bottom: 20, right: 0) : .init(top: altoArriba, left: 0, bottom: altoAbajo, right: 0),
            hojaAbajo: panel ? 0 : 340,
            alTocar: { lugares, punto, apretado in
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

    private func elegir(_ p: PuntoRuta) {
        let l = datos.catalogo.lugares.first { Nav.distanciaNm($0.punto, p.punto) < 0.3 && $0.codigo == p.codigo }
        elegido = QueHay(lugares: [l ?? Lugar(clase: .coordenada, codigo: p.codigo, nombre: p.nombre, lat: p.lat, lon: p.lon)], punto: p.punto)
    }

    @ViewBuilder
    private func contenido(_ h: Hoja, panel: Bool) -> some View {
        Group {
            switch h {
            case .capas:
                MenuDeCapas().presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium))
            case .ruta:
                NavigationStack { PanelDeRuta(aviones: aviones, lectura: lectura, abrir: { hoja = $0 }) }
                    .presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium))
            case .buscar:
                BuscarEnElMapa(volando: volando, lectura: lectura, elegir: { l in
                    hoja = nil
                    elegido = QueHay(lugares: [l], punto: l.punto)
                })
            case .volar: EmpezarVuelo(aviones: aviones)
            case .enVuelo: MasEnVuelo(avion: avion).presentationDetents([.medium, .large])
            case .grabado: NavigationStack { VueloGrabadoView() }
            case .lugar(let q):
                VistaQueHay(que: q, volando: volando, lectura: lectura, abrirFicha: { hoja = .ficha($0) }, cerrar: { elegido = nil })
                    .presentationDetents([.height(330), .large]).presentationBackgroundInteraction(.enabled(upThrough: .height(330)))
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
        if volando { seguir = true }
        await abrirPendiente()
        #if DEBUG
        // Para las capturas con `simctl`: VECTOR_MAPA_RUTA="SADF SAAK", VECTOR_MAPA_HOJA=capas.
        if let r = Config.desarrollo("VECTOR_MAPA_RUTA"), activa.ruta.texto != r { await activa.escribir(r) }
        switch Config.desarrollo("VECTOR_MAPA_HOJA") {
        case "capas": hoja = .capas
        case "ruta": hoja = .ruta
        case "buscar": hoja = .buscar
        case "volar": hoja = .volar
        case "enVuelo": hoja = .enVuelo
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

/// Pegados al borde derecho: capas, seguir, orientación y zoom.
private struct BotonesDelMapa: View {
    @Binding var seguir: Bool
    @Binding var distancia: Double
    @Binding var derrotaArriba: Bool
    let hayPosicion: Bool
    let conPanel: Binding<Bool>?
    let capas: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let conPanel {
                boton(conPanel.wrappedValue ? "sidebar.left" : "sidebar.leading", "Panel", activo: conPanel.wrappedValue) { conPanel.wrappedValue.toggle() }
            }
            boton("square.3.layers.3d", "Capas", accion: capas)
            boton(seguir ? "location.fill" : "location", "Seguir al avión", activo: seguir) { seguir.toggle() }
                .disabled(!hayPosicion)
            boton(derrotaArriba ? "location.north.line.fill" : "n.circle", derrotaArriba ? "Derrota arriba" : "Norte arriba", activo: derrotaArriba) {
                derrotaArriba.toggle()
                if hayPosicion { seguir = true }
            }
            boton("plus", "Acercar") { distancia = max(2_000, distancia / 1.8) }
            boton("minus", "Alejar") { distancia = min(4_000_000, distancia * 1.8) }
        }
        .background(Tema.noche.opacity(0.88), in: UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, style: .continuous))
    }

    private func boton(_ icono: String, _ nombre: String, activo: Bool = false, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: icono)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(activo ? Tema.cian : .white)
                .frame(width: 50, height: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nombre)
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
