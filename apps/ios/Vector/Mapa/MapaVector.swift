import MapKit
import SwiftUI

/// El mapa de Vector (rehecho en la 0.11): `MKMapView`, porque el `Map` de SwiftUI no acepta teselas.
/// Es el mismo para preparar y para volar.
///
/// - **Capas superpuestas**: cartas del AIP y nubes, cada una con su opacidad; espacios aéreos con su
///   nombre y sus límites; corredores; puntos según el zoom; METAR; tráfico.
/// - **Tocar** un punto avisa con `alTocar` (la pantalla muestra qué hay); **mantener apretado** en
///   cualquier lado también, con la coordenada.
/// - **La ruta se arrastra**: apretando sobre la línea sale un punto nuevo y sobre un punto se mueve
///   ése; se engancha al aeródromo, radioayuda o punto más cercano y al soltar llama a `alMover`.
/// - Con `seguir`, centra el avión; con `derrotaArriba`, gira y lo deja más abajo.
struct MapaVector: UIViewRepresentable {
    struct Arrastre { var esPunto: Bool; var indice: Int }

    var ruta: [PuntoRuta] = []
    var proximo: Int? = nil
    var estela: [CLLocationCoordinate2D] = []
    var avion: Lectura? = nil
    var trafico: [Trafico.Avion] = []
    var datos: DatosVuelo?
    var catalogo: Catalogo
    var capas: Set<Capa>
    var opacidad: [Capa: Double]
    var fondo: FondoMapa
    var metar: [TiempoEnElMapa.Estacion] = []
    var elegido: Punto? = nil
    var derrotaArriba = false
    @Binding var seguir: Bool
    @Binding var distancia: Double
    /// Cambiarlo encuadra la ruta.
    var encuadre: Int = 0
    /// Lo que tapan las bandas de arriba y de abajo.
    var tapado = UIEdgeInsets.zero
    /// Lo que tapa la hoja de lo elegido (0 si va en el panel).
    var hojaAbajo: CGFloat = 0
    var alTocar: ([Lugar], Punto, Bool) -> Void = { _, _, _ in }
    var alMover: (Arrastre, PuntoRuta) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinador { Coordinador(self) }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        let c = context.coordinator
        m.delegate = c
        m.showsCompass = false
        m.showsScale = false
        m.isRotateEnabled = false
        m.isPitchEnabled = false
        m.setRegion(MKCoordinateRegion(center: .init(latitude: -34.6, longitude: -58.6), latitudinalMeters: 120_000, longitudinalMeters: 120_000), animated: false)
        let toque = UITapGestureRecognizer(target: c, action: #selector(Coordinador.tocar(_:)))
        toque.delegate = c
        m.addGestureRecognizer(toque)
        let apretar = UILongPressGestureRecognizer(target: c, action: #selector(Coordinador.apretar(_:)))
        apretar.minimumPressDuration = 0.3
        apretar.allowableMovement = 12
        apretar.delegate = c
        m.addGestureRecognizer(apretar)
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        let c = context.coordinator
        c.padre = self
        c.ponerFondo(m)
        c.ponerImagenes(m)
        c.ponerEspacios(m)
        c.ponerLugares(m)
        c.ponerMetar(m)
        c.ponerRuta(m)
        c.ponerEstela(m, estela)
        c.ponerTrafico(m, trafico)
        c.ponerAvion(m, avion)
        c.ponerElegido(m)
        c.mover(m)
    }

    final class Coordinador: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var padre: MapaVector
        private var encuadreVisto = 0
        /// La última `distancia` atendida y la última que anotamos nosotros (del encuadre o de los dedos).
        private var distanciaPedida: Double?
        private var distanciaPropia: Double = 0
        private var fondoVisto: FondoMapa?
        private var imagenes: [Capa: MKTileOverlay] = [:]
        private var espaciosVistos = ""
        private var dibujos: [MKOverlay] = []
        private var nombres: [NombreAnotado] = []
        private var lugaresVistos: [String: LugarAnotado] = [:]
        private var lugaresClave = ""
        private var metarVisto: [String: MetarAnotado] = [:]
        private var metarClave: [TiempoEnElMapa.Estacion] = []
        private var rutaVista: [PuntoRuta] = []
        private var proximoVisto: Int?
        private var lineas: [MKPolyline] = []
        private var puntos: [PuntoAnotado] = []
        private var lineaEstela: MKPolyline?
        private var estelaVista = 0
        private var traficoVisto: [String: AvionAnotado] = [:]
        private var propio: AvionAnotado?
        private var delAvion: [MKOverlay] = []
        private var marcas: [NombreAnotado] = []
        private var avionDibujado: Lectura?
        private var ayudasVistas: Set<Capa> = []
        private var marcaElegida: ElegidoAnotado?
        private var porGesto = false
        private var centradoEn: (Lectura, Double, Bool, UIEdgeInsets)?

        init(_ p: MapaVector) { padre = p }

        // MARK: fondo e imágenes

        func ponerFondo(_ m: MKMapView) {
            guard fondoVisto != padre.fondo else { return }
            fondoVisto = padre.fondo
            m.overrideUserInterfaceStyle = padre.fondo == .claro ? .light : .dark
            // Los aeropuertos de Apple se apagan acá: la configuración pisa el filtro del mapa.
            switch padre.fondo {
            case .oscuro, .claro:
                let c = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
                c.pointOfInterestFilter = .excludingAll
                m.preferredConfiguration = c
            case .satelite:
                let c = MKHybridMapConfiguration(elevationStyle: .flat)
                c.pointOfInterestFilter = .excludingAll
                m.preferredConfiguration = c
            }
        }

        /// De abajo hacia arriba: superior, inferior, VFR, nubes.
        func ponerImagenes(_ m: MKMapView) {
            let orden: [Capa] = [.cartaSup, .cartaInf, .cartaVfr, .nubes]
            for c in orden {
                let quiere = padre.capas.contains(c)
                if let o = imagenes[c], !quiere || ((o as? CapaCarta).map { $0.airac != airac } ?? false) {
                    m.removeOverlay(o)
                    imagenes[c] = nil
                }
                if quiere, imagenes[c] == nil {
                    let o: MKTileOverlay
                    if c == .nubes { o = CapaNubes() } else {
                        guard let carta = padre.datos?.cartas?.capas.first(where: { $0.id == c.rawValue }) else { continue }
                        o = CapaCarta(carta, airac: airac)
                    }
                    let debajo = orden.prefix { $0 != c }.filter { imagenes[$0] != nil }.count
                    imagenes[c] = o
                    m.insertOverlay(o, at: debajo, level: .aboveRoads)
                }
                if let o = imagenes[c], let r = m.renderer(for: o) {
                    let a = padre.opacidad[c] ?? 0.9
                    if abs(r.alpha - a) > 0.001 { r.alpha = a; r.setNeedsDisplay() }
                }
            }
        }

        /// Sobre una carta o el fondo claro, los nombres llevan fondo.
        private var sobreClaro: Bool { padre.fondo == .claro || !padre.capas.isDisjoint(with: [.cartaInf, .cartaSup, .cartaVfr]) }

        private var airac: String { padre.datos?.cartas?.airac ?? "" }

        // MARK: espacios

        func ponerEspacios(_ m: MKMapView) {
            let deEspacios: [Capa] = [.tma, .ctr, .atz, .firs, .corredores, .sectores, .visuales]
            let clave = deEspacios.filter { padre.capas.contains($0) }.map(\.rawValue).joined(separator: ",") + "·\(padre.datos?.version ?? "")·\(sobreClaro)"
            guard clave != espaciosVistos, let d = padre.datos else { return }
            espaciosVistos = clave
            m.removeOverlays(dibujos)
            m.removeAnnotations(nombres)
            dibujos = []
            nombres = []
            func coords(_ p: [[Double]]) -> [CLLocationCoordinate2D] { p.map { .init(latitude: $0[0], longitude: $0[1]) } }
            func poligono(_ p: [[Double]], _ huecos: [[[Double]]] = [], _ t: String) {
                guard p.count >= 3 else { return }
                let o = MKPolygon(coordinates: coords(p), count: p.count, interiorPolygons: huecos.map { MKPolygon(coordinates: coords($0), count: $0.count) })
                o.title = t
                dibujos.append(o)
            }
            func linea(_ p: [[Double]], _ t: String) {
                guard p.count > 1 else { return }
                let o = MKPolyline(coordinates: coords(p), count: p.count)
                o.title = t
                dibujos.append(o)
            }
            func nombre(_ texto: String, _ lat: Double, _ lon: Double, _ color: UIColor, desde ancho: Double) {
                let a = NombreAnotado()
                a.coordinate = .init(latitude: lat, longitude: lon)
                a.texto = texto; a.color = color; a.anchoMaximo = ancho
                nombres.append(a)
            }
            if padre.capas.contains(.firs) { for f in d.firs { for b in f.bordes { linea(b, "fir") } } }
            if padre.capas.contains(.sectores) {
                for s in d.sectores {
                    poligono(s.poligono, [], "sector")
                    if let c = Self.centro(s.poligono) { nombre("\(s.nombre)\nhasta \(EnVuelo.miles(s.techoFt)) ft", c.0, c.1, .systemTeal, desde: 90_000) }
                }
            }
            if padre.capas.contains(.corredores) {
                for c in d.corredores {
                    poligono(c.banda ?? [], [], "corredor")
                    let medio = c.eje[c.eje.count / 2], antes = c.eje[max(0, c.eje.count / 2 - 1)]
                    nombre("\(c.nombre)\nhasta \(EnVuelo.miles(c.fuera.techoFt)) ft\(c.agl ? " AGL" : "")", (medio[0] + antes[0]) / 2, (medio[1] + antes[1]) / 2, .systemTeal, desde: 90_000)
                }
            }
            for (capa, tipo, ancho) in [(Capa.tma, "TMA", 900_000.0), (.ctr, "CTR", 260_000), (.atz, "ATZ", 110_000)] where padre.capas.contains(capa) {
                for e in d.espacios where e.tipo == tipo {
                    poligono(e.poligono, e.huecos, tipo)
                    // Arriba, contra el borde: en el centro está el aeródromo con su código.
                    if let n = e.poligono.max(by: { $0[0] < $1[0] }) { nombre("\(e.nombre)\n\(e.limites)", n[0], n[1], Self.color(tipo), desde: ancho) }
                }
            }
            if padre.capas.contains(.visuales), let v = d.visuales {
                for via in v.vias { for t in via.tramos { linea(t, "via") } }
                for p in v.procedimientos {
                    linea(p.puntos, p.tipo)
                    if let m = p.puntos.dropFirst(p.puntos.count / 2).first {
                        nombre(p.titulo, m[0], m[1], p.tipo == "llegada" ? .systemCyan : .systemPink, desde: 26_000)
                    }
                }
                for r in v.referencias { nombre(r.nombre, r.lat, r.lon, .systemOrange, desde: 40_000) }
            }
            m.addOverlays(dibujos, level: .aboveRoads)
            // Las teselas van siempre abajo de los dibujos.
            for c in [Capa.nubes, .cartaVfr, .cartaInf, .cartaSup] { if let o = imagenes[c] { m.removeOverlay(o); m.insertOverlay(o, at: 0, level: .aboveRoads) } }
            nombresPuestos = []
            ponerNombres(m)
        }

        private var nombresPuestos: Set<ObjectIdentifier> = []

        /// Los nombres de los espacios, sólo cuando entran: lejos ensucian.
        private func ponerNombres(_ m: MKMapView) {
            let ancho = Self.anchoM(m)
            for n in nombres {
                let va = ancho <= n.anchoMaximo
                let id = ObjectIdentifier(n)
                if va, nombresPuestos.insert(id).inserted { m.addAnnotation(n) } else if !va, nombresPuestos.remove(id) != nil { m.removeAnnotation(n) }
            }
        }

        static func centro(_ p: [[Double]]) -> (Double, Double)? {
            guard !p.isEmpty else { return nil }
            return (p.map { $0[0] }.reduce(0, +) / Double(p.count), p.map { $0[1] }.reduce(0, +) / Double(p.count))
        }

        static func color(_ tipo: String) -> UIColor {
            switch tipo { case "TMA": .systemBlue; case "CTR": .systemPink; default: .systemPurple }
        }

        /// El del texto, más claro que el del borde: sobre el fondo oscuro se tiene que leer.
        static func claro(_ c: UIColor) -> UIColor {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            c.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getRed(&r, green: &g, blue: &b, alpha: nil)
            return UIColor(red: r + (1 - r) * 0.55, green: g + (1 - g) * 0.55, blue: b + (1 - b) * 0.55, alpha: 1)
        }

        /// Cuántos metros se ven de lado a lado.
        static func anchoM(_ m: MKMapView) -> Double {
            m.visibleMapRect.width / MKMapPointsPerMeterAtLatitude(m.centerCoordinate.latitude)
        }

        // MARK: lugares

        /// Las clases que se ven a este zoom.
        private func clases(_ ancho: Double) -> (Lugar) -> Bool {
            let c = padre.capas
            return { l in
                switch l.clase {
                case .aerodromo:
                    if l.controlado == true || l.tamano == "L" { return c.contains(.aerodromos) && ancho < 2_500_000 }
                    if l.tamano == "M" { return c.contains(.aerodromos) && ancho < 700_000 }
                    return c.contains(.chicos) && ancho < 260_000
                case .radioayuda: return c.contains(.radioayudas) && ancho < 500_000
                case .vfr: return c.contains(.puntosVfr) && ancho < 130_000
                case .fix: return c.contains(.fixes) && ancho < 260_000
                case .coordenada: return false
                }
            }
        }

        func ponerLugares(_ m: MKMapView) {
            let r = m.visibleMapRect
            guard r.width > 0 else { return }
            let ancho = Self.anchoM(m)
            let prendidas = [Capa.aerodromos, .chicos, .radioayudas, .puntosVfr, .fixes].filter { padre.capas.contains($0) }.map(\.rawValue).joined()
            // Se rehace cuando se movió un cuarto de pantalla o cambió el zoom, no con cada lectura del GPS.
            let paso = max(1, r.width / 4)
            let clave = "\(prendidas)|\(Int(log2(r.width) * 3))|\(Int(r.midX / paso))|\(Int(r.midY / paso))|\(padre.catalogo.lugares.count)"
            guard clave != lugaresClave else { return }
            lugaresClave = clave
            let visible = clases(ancho)
            let grande = r.insetBy(dx: -r.width * 0.3, dy: -r.height * 0.3)
            var quedan: Set<String> = []
            var nuevos: [LugarAnotado] = []
            for l in padre.catalogo.lugares where visible(l) {
                guard grande.contains(MKMapPoint(.init(latitude: l.lat, longitude: l.lon))) else { continue }
                quedan.insert(l.id)
                if lugaresVistos[l.id] == nil {
                    let a = LugarAnotado(l)
                    lugaresVistos[l.id] = a
                    nuevos.append(a)
                }
            }
            let sobran = lugaresVistos.filter { !quedan.contains($0.key) }
            m.removeAnnotations(Array(sobran.values))
            for k in sobran.keys { lugaresVistos[k] = nil }
            m.addAnnotations(nuevos)
        }

        func ponerMetar(_ m: MKMapView) {
            let lista = padre.capas.contains(.metar) ? padre.metar : []
            guard lista != metarClave else { return }
            metarClave = lista
            m.removeAnnotations(Array(metarVisto.values))
            // En el aeródromo del catálogo, si está: la estación viene con coordenadas de otra fuente y el aro queda corrido.
            metarVisto = Dictionary(lista.map { e in (e.icaoId, MetarAnotado(e, en: padre.catalogo.punto(e.icaoId)?.punto)) }, uniquingKeysWith: { a, _ in a })
            m.addAnnotations(Array(metarVisto.values))
        }

        func ponerElegido(_ m: MKMapView) {
            if let e = padre.elegido {
                if let a = marcaElegida, a.coordinate.latitude == e.lat, a.coordinate.longitude == e.lon { return }
                if let a = marcaElegida { m.removeAnnotation(a) }
                let a = ElegidoAnotado()
                a.coordinate = .init(latitude: e.lat, longitude: e.lon)
                marcaElegida = a
                m.addAnnotation(a)
                // Buscado o tocado en la ruta, puede estar afuera o abajo de la hoja: se lo trae a la vista.
                let s = m.convert(a.coordinate, toPointTo: m)
                let abajo = max(padre.tapado.bottom, padre.hojaAbajo)
                let visto = m.bounds.inset(by: UIEdgeInsets(top: padre.tapado.top + 30, left: 24, bottom: abajo + 30, right: 64))
                if m.bounds.height > 0, visto.width > 0, visto.height > 0, !visto.contains(s) {
                    DispatchQueue.main.async { self.padre.seguir = false }
                    let medio = m.convert(CGPoint(x: m.bounds.midX - (visto.midX - s.x), y: m.bounds.midY - (visto.midY - s.y)), toCoordinateFrom: m)
                    m.setCenter(medio, animated: true)
                }
            } else if let a = marcaElegida {
                m.removeAnnotation(a)
                marcaElegida = nil
            }
        }

        // MARK: ruta

        func ponerRuta(_ m: MKMapView) {
            // Con el dedo encima, la línea la maneja el arrastre.
            guard arrastre == nil else { return }
            if padre.ruta == rutaVista && padre.proximo == proximoVisto { return }
            rutaVista = padre.ruta
            proximoVisto = padre.proximo
            dibujarRuta(m, padre.ruta, padre.proximo)
        }

        private func dibujarRuta(_ m: MKMapView, _ ruta: [PuntoRuta], _ proximo: Int?) {
            m.removeOverlays(lineas)
            m.removeAnnotations(puntos)
            lineas = []
            puntos = ruta.enumerated().map { i, p in
                let a = PuntoAnotado()
                a.coordinate = .init(latitude: p.lat, longitude: p.lon)
                // De dónde salió un "directo a": el avión está encima, el cartel no dice nada.
                a.title = p.nombre == "Posición" && (proximo ?? 0) > i ? nil : Planilla.nombreCorto(p)
                a.esProximo = i == proximo
                a.volado = proximo.map { i < $0 } ?? false
                return a
            }
            // Lo volado apagado, el tramo de ahora en blanco y lo que falta en magenta, con un borde oscuro
            // para que se lea sobre las cartas.
            for i in 1..<max(1, ruta.count) {
                let c = [ruta[i - 1], ruta[i]].map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
                for t in ["borde", proximo.map { i < $0 ? "volado" : i == $0 ? "actual" : "ruta" } ?? "ruta"] {
                    let l = MKPolyline(coordinates: c, count: 2)
                    l.title = t
                    lineas.append(l)
                }
            }
            lineas.sort { ($0.title == "borde" ? 0 : 1) < ($1.title == "borde" ? 0 : 1) }
            m.addOverlays(lineas, level: .aboveLabels)
            m.addAnnotations(puntos)
        }

        func ponerEstela(_ m: MKMapView, _ estela: [CLLocationCoordinate2D]) {
            if estela.count == estelaVista, lineaEstela != nil || estela.count < 2 { return }
            estelaVista = estela.count
            let vieja = lineaEstela
            if estela.count > 1 {
                let l = MKPolyline(coordinates: estela, count: estela.count)
                l.title = "estela"
                m.addOverlay(l, level: .aboveLabels)
                lineaEstela = l
            } else {
                lineaEstela = nil
            }
            if let vieja { m.removeOverlay(vieja) }
        }

        // MARK: aviones

        func ponerTrafico(_ m: MKMapView, _ aviones: [Trafico.Avion]) {
            let nuevos = Dictionary(aviones.map { ($0.hex, $0) }, uniquingKeysWith: { a, _ in a })
            for (hex, a) in traficoVisto where nuevos[hex] == nil {
                m.removeAnnotation(a)
                traficoVisto[hex] = nil
            }
            for (hex, t) in nuevos {
                let a = traficoVisto[hex] ?? {
                    let n = AvionAnotado()
                    n.esPropio = false
                    traficoVisto[hex] = n
                    n.coordinate = .init(latitude: t.lat, longitude: t.lon)
                    m.addAnnotation(n)
                    return n
                }()
                a.coordinate = .init(latitude: t.lat, longitude: t.lon)
                a.rumbo = t.track
                a.title = [t.r ?? t.vuelo, Self.altura(t.altFt, propia: padre.avion?.altitudFt)].compactMap { $0 }.joined(separator: " ")
                (m.view(for: a) as? VistaAvion)?.actualizar(a, giro: m.camera.heading)
            }
        }

        /// Con altura propia, la diferencia en cientos de pies ("+05"), como en un TCAS; sin ella, la altitud.
        static func altura(_ alt: Double?, propia: Double?) -> String? {
            guard let alt else { return nil }
            guard let propia else { return "\(Formato.entero(Int((alt / 100).rounded()) * 100)) ft" }
            let d = Int(((alt - propia) / 100).rounded())
            return String(format: "%@%02d", d >= 0 ? "+" : "−", abs(d))
        }

        func ponerAvion(_ m: MKMapView, _ l: Lectura?) {
            guard let l else {
                if let p = propio { m.removeAnnotation(p); propio = nil }
                m.removeOverlays(delAvion); m.removeAnnotations(marcas)
                delAvion = []; marcas = []; avionDibujado = nil
                return
            }
            let c = CLLocationCoordinate2D(latitude: l.lat, longitude: l.lon)
            if let a = propio {
                a.rumbo = l.rumbo ?? a.rumbo
                (m.view(for: a) as? VistaAvion)?.actualizar(a, giro: m.camera.heading)
                // Entre una lectura y la siguiente se desliza, en vez de saltar.
                if a.coordinate.latitude != c.latitude || a.coordinate.longitude != c.longitude {
                    UIView.animate(withDuration: 0.9, delay: 0, options: [.curveLinear, .beginFromCurrentState, .allowUserInteraction]) { a.coordinate = c }
                }
            } else {
                let n = AvionAnotado()
                n.coordinate = c
                n.rumbo = l.rumbo
                propio = n
                m.addAnnotation(n)
            }
            ponerAyudas(m, l)
        }

        /// Los anillos y dónde vas a estar en 2, 5 y 10 minutos si seguís así.
        private func ponerAyudas(_ m: MKMapView, _ l: Lectura) {
            let quiere = padre.capas.intersection([.anillos, .vector])
            guard l != avionDibujado || quiere != ayudasVistas else { return }
            avionDibujado = l
            ayudasVistas = quiere
            let viejos = delAvion, viejas = marcas
            delAvion = []; marcas = []
            let p = Punto(lat: l.lat, lon: l.lon)
            func marca(_ t: String, _ q: Punto, _ color: UIColor) {
                let a = NombreAnotado()
                a.coordinate = .init(latitude: q.lat, longitude: q.lon); a.texto = t; a.color = color
                marcas.append(a)
            }
            if quiere.contains(.anillos) {
                for nm in [5.0, 10, 20] {
                    let o = MKCircle(center: .init(latitude: l.lat, longitude: l.lon), radius: nm * 1852)
                    o.title = "anillo"
                    delAvion.append(o)
                    marca("\(Int(nm)) NM", Nav.puntoDesde(p, 0, nm), .white)
                }
            }
            if quiere.contains(.vector), let gs = l.gsKt, gs > 25, let rumbo = l.rumbo {
                let fin = Nav.puntoDesde(p, rumbo, gs / 6)
                let o = MKPolyline(coordinates: [.init(latitude: l.lat, longitude: l.lon), .init(latitude: fin.lat, longitude: fin.lon)], count: 2)
                o.title = "vector"
                delAvion.append(o)
                for min in [2.0, 5, 10] { marca("\(Int(min))′", Nav.puntoDesde(p, rumbo, gs * min / 60), UIColor(Tema.cian)) }
            }
            m.addOverlays(delAvion, level: .aboveLabels)
            m.addAnnotations(marcas)
            m.removeOverlays(viejos)
            m.removeAnnotations(viejas)
        }

        // MARK: cámara

        func mover(_ m: MKMapView) {
            if padre.encuadre != encuadreVisto, m.bounds.width > 0 {
                encuadreVisto = padre.encuadre
                encuadrar(m, padre.ruta)
                return
            }
            guard arrastre == nil else { return }
            if padre.seguir, let a = padre.avion {
                if let c = centradoEn, c.0 == a, c.1 == padre.distancia, c.2 == padre.derrotaArriba, c.3 == padre.tapado { return }
                distanciaPedida = padre.distancia
                centradoEn = (a, padre.distancia, padre.derrotaArriba, padre.tapado)
                let giro = padre.derrotaArriba ? (a.rumbo ?? m.camera.heading) : 0
                // El centro de lo que se ve entre las bandas; con la derrota arriba, el avión a un cuarto del borde de abajo.
                let alto = max(1, m.bounds.height)
                let libre = alto - padre.tapado.top - padre.tapado.bottom
                let y = padre.tapado.top + libre * (padre.derrotaArriba ? 0.74 : 0.5)
                let metros = padre.distancia * 0.536 * (y - alto / 2) / alto
                let centro = Nav.puntoDesde(Punto(lat: a.lat, lon: a.lon), giro, metros / 1852)
                camara(m, centro, padre.distancia, giro)
            } else if padre.distancia != distanciaPedida {
                // Sólo si la pidió la pantalla (+ y −). Comparar contra el mapa volvía atrás un encuadre cuando
                // entraba una lectura del GPS antes de que se anotara el zoom nuevo.
                let primera = distanciaPedida == nil
                distanciaPedida = padre.distancia
                guard !primera, abs(padre.distancia - distanciaPropia) > 1 else { return }
                camara(m, Punto(lat: m.centerCoordinate.latitude, lon: m.centerCoordinate.longitude), padre.distancia, padre.derrotaArriba ? m.camera.heading : 0)
            } else if !padre.derrotaArriba, m.camera.heading != 0, !padre.seguir {
                camara(m, Punto(lat: m.centerCoordinate.latitude, lon: m.centerCoordinate.longitude), m.camera.centerCoordinateDistance, 0)
            }
        }

        private func camara(_ m: MKMapView, _ c: Punto, _ distancia: Double, _ giro: Double) {
            distanciaPropia = distancia
            m.setCamera(MKMapCamera(lookingAtCenter: .init(latitude: c.lat, longitude: c.lon), fromDistance: distancia, pitch: 0, heading: giro), animated: true)
        }

        private func encuadrar(_ m: MKMapView, _ ruta: [PuntoRuta]) {
            guard !ruta.isEmpty else { return }
            var r = MKMapRect.null
            for p in ruta {
                let q = MKMapPoint(.init(latitude: p.lat, longitude: p.lon))
                r = r.union(MKMapRect(x: q.x, y: q.y, width: 1, height: 1))
            }
            // Un solo punto: unas 20 NM alrededor.
            let minimo = 37_000 * MKMapPointsPerMeterAtLatitude(ruta[0].lat)
            if r.width < minimo && r.height < minimo { r = r.insetBy(dx: -minimo / 2, dy: -minimo / 2) }
            let t = padre.tapado
            m.setVisibleMapRect(r, edgePadding: UIEdgeInsets(top: t.top + 44, left: 44, bottom: t.bottom + 44, right: 74), animated: true)
        }

        func mapView(_ m: MKMapView, regionWillChangeAnimated animated: Bool) {
            // Un gesto del piloto (no un `setCamera` nuestro) suelta el seguimiento.
            let gesto = m.subviews.first?.gestureRecognizers?.contains { $0.state == .began || $0.state == .changed } ?? false
            porGesto = gesto
            if gesto && padre.seguir { DispatchQueue.main.async { self.padre.seguir = false } }
        }

        func mapView(_ m: MKMapView, regionDidChangeAnimated animated: Bool) {
            let d = m.camera.centerCoordinateDistance
            // El encuadre y los dedos cambian el zoom: se anota, para que + y − sigan desde ahí.
            if porGesto || !padre.seguir {
                distanciaPropia = d
                if abs(d - padre.distancia) > 1 { DispatchQueue.main.async { self.padre.distancia = d } }
            }
            porGesto = false
            ponerLugares(m)
            ponerNombres(m)
            for a in m.annotations { if let v = m.view(for: a) as? VistaAvion, let av = a as? AvionAnotado { v.actualizar(av, giro: m.camera.heading) } }
        }

        // MARK: tocar

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
            // El doble toque del mapa (zoom) no abre nada; el resto convive.
            !(o is UITapGestureRecognizer && (o as! UITapGestureRecognizer).numberOfTapsRequired > 1)
        }

        /// Lo que hay cerca del dedo, del más cerca al más lejos: lo dibujado y los puntos de la ruta.
        private func bajoElDedo(_ m: MKMapView, _ q: CGPoint, radio: CGFloat) -> [Lugar] {
            var out: [(Lugar, CGFloat)] = []
            for a in lugaresVistos.values {
                let s = m.convert(a.coordinate, toPointTo: m)
                let d = hypot(s.x - q.x, s.y - q.y)
                if d <= radio { out.append((a.lugar, d)) }
            }
            for p in padre.ruta {
                let s = m.convert(CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), toPointTo: m)
                let d = hypot(s.x - q.x, s.y - q.y)
                if d <= radio, !out.contains(where: { Nav.distanciaNm($0.0.punto, p.punto) < 0.3 }) {
                    let l = padre.catalogo.lugares.first { $0.codigo == p.codigo && Nav.distanciaNm($0.punto, p.punto) < 0.3 }
                    out.append((l ?? Lugar(clase: .coordenada, codigo: p.codigo, nombre: p.nombre, lat: p.lat, lon: p.lon), d))
                }
            }
            // A la misma distancia (el VOR sobre el aeródromo), primero el aeródromo.
            return out.sorted { abs($0.1 - $1.1) > 8 ? $0.1 < $1.1 : $0.0.clase.rawValue < $1.0.clase.rawValue }.map(\.0)
        }

        @objc func tocar(_ g: UITapGestureRecognizer) {
            guard let m = g.view as? MKMapView, g.state == .ended else { return }
            let q = g.location(in: m)
            let c = m.convert(q, toCoordinateFrom: m)
            padre.alTocar(bajoElDedo(m, q, radio: 30), Punto(lat: c.latitude, lon: c.longitude), false)
        }

        // MARK: arrastrar la ruta

        private var arrastre: Arrastre?
        private var enganche: PuntoRuta?
        private var rotulo: UILabel?
        private let vibrar = UISelectionFeedbackGenerator()

        @objc func apretar(_ g: UILongPressGestureRecognizer) {
            guard let m = g.view as? MKMapView else { return }
            let q = g.location(in: m)
            switch g.state {
            case .began:
                guard let a = queSeAgarra(m, q) else {
                    let c = m.convert(q, toCoordinateFrom: m)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    padre.alTocar(bajoElDedo(m, q, radio: 30), Punto(lat: c.latitude, lon: c.longitude), true)
                    return
                }
                arrastre = a
                enganche = nil
                m.isScrollEnabled = false
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                let l = UILabel()
                l.font = UIFont(name: "IBMPlexMono-SemiBold", size: 14) ?? .monospacedSystemFont(ofSize: 14, weight: .semibold)
                l.textColor = UIColor(Tema.noche)
                l.backgroundColor = UIColor(Tema.cian)
                l.textAlignment = .center
                l.layer.cornerRadius = 8
                l.clipsToBounds = true
                m.addSubview(l)
                rotulo = l
                arrastrar(m, q)
            case .changed:
                if arrastre != nil { arrastrar(m, q) }
            case .ended:
                guard let a = arrastre else { return }
                let p = enganche
                terminar(m)
                if let p { padre.alMover(a, p) }
            case .cancelled, .failed:
                if arrastre != nil { terminar(m) }
            default: break
            }
        }

        private func terminar(_ m: MKMapView) {
            arrastre = nil
            enganche = nil
            m.isScrollEnabled = true
            rotulo?.removeFromSuperview()
            rotulo = nil
            // Lo dibujado era el borrador: se redibuja con lo que decida la pantalla.
            rutaVista = []
            proximoVisto = nil
            dibujarRuta(m, padre.ruta, padre.proximo)
            rutaVista = padre.ruta
            proximoVisto = padre.proximo
        }

        /// Un punto de la ruta a menos de 26 puntos del dedo, o un tramo a menos de 20.
        private func queSeAgarra(_ m: MKMapView, _ q: CGPoint) -> Arrastre? {
            let s = padre.ruta.map { m.convert(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon), toPointTo: m) }
            if let i = s.indices.min(by: { hypot(s[$0].x - q.x, s[$0].y - q.y) < hypot(s[$1].x - q.x, s[$1].y - q.y) }),
               hypot(s[i].x - q.x, s[i].y - q.y) < 26 { return Arrastre(esPunto: true, indice: i) }
            guard s.count > 1 else { return nil }
            var mejor: (Int, CGFloat)?
            for i in 1..<s.count {
                let a = s[i - 1], b = s[i], dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
                let t = l2 > 0 ? max(0, min(1, ((q.x - a.x) * dx + (q.y - a.y) * dy) / l2)) : 0
                let d = hypot(q.x - a.x - t * dx, q.y - a.y - t * dy)
                if d < 20, mejor == nil || d < mejor!.1 { mejor = (i - 1, d) }
            }
            return mejor.map { Arrastre(esPunto: false, indice: $0.0) }
        }

        private func arrastrar(_ m: MKMapView, _ q: CGPoint) {
            guard let a = arrastre else { return }
            let c = m.convert(q, toCoordinateFrom: m)
            let actual = a.esPunto ? padre.ruta[a.indice] : nil
            let cerca = bajoElDedo(m, q, radio: 34).first { l in actual.map { Nav.distanciaNm($0.punto, l.punto) > 0.3 } ?? true }
            let p = padre.catalogo.puntoDeRuta(cerca ?? Lugar(clase: .coordenada, codigo: "", nombre: "Posición", lat: c.latitude, lon: c.longitude))
            if cerca != nil, p.codigo != enganche?.codigo { vibrar.selectionChanged() }
            enganche = p
            var r = padre.ruta
            if a.esPunto { r[a.indice] = p } else { r.insert(p, at: a.indice + 1) }
            dibujarRuta(m, r, nil)
            // El rótulo, arriba del dedo: a dónde se engancha y cuánto queda de ruta.
            let nm = zip(r, r.dropFirst()).reduce(0) { $0 + Nav.distanciaNm($1.0.punto, $1.1.punto) }
            rotulo?.text = "\(cerca.map { $0.clase == .coordenada ? $0.nombre : $0.codigo } ?? "Punto libre") · \(Aviso.nmCorto(nm)) NM"
            if let l = rotulo {
                let t = l.intrinsicContentSize
                l.bounds = CGRect(x: 0, y: 0, width: t.width + 20, height: 30)
                l.center = CGPoint(x: min(max(q.x, l.bounds.width / 2 + 8), m.bounds.width - l.bounds.width / 2 - 8), y: max(padre.tapado.top + 24, q.y - 64))
                m.bringSubviewToFront(l)
            }
        }

        // MARK: dibujo

        func mapView(_ m: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let t = overlay as? MKTileOverlay {
                let r = MKTileOverlayRenderer(tileOverlay: t)
                let capa = imagenes.first { $0.value === t }?.key
                r.alpha = capa.flatMap { padre.opacidad[$0] } ?? 0.9
                return r
            }
            if let c = overlay as? MKCircle {
                let r = MKCircleRenderer(circle: c)
                r.strokeColor = UIColor.white.withAlphaComponent(0.45)
                r.lineWidth = 1
                return r
            }
            if let p = overlay as? MKPolygon {
                let r = MKPolygonRenderer(polygon: p)
                switch p.title {
                case "corredor":
                    r.fillColor = UIColor.systemTeal.withAlphaComponent(0.20)
                    r.strokeColor = UIColor.systemTeal.withAlphaComponent(0.7)
                    r.lineWidth = 1
                case "sector":
                    r.fillColor = UIColor.systemTeal.withAlphaComponent(0.08)
                    r.strokeColor = UIColor.systemTeal.withAlphaComponent(0.7)
                    r.lineWidth = 1
                    r.lineDashPattern = [4, 4]
                default:
                    let color = Self.color(p.title ?? "")
                    r.strokeColor = color.withAlphaComponent(0.9)
                    r.fillColor = color.withAlphaComponent(p.title == "TMA" ? 0.03 : 0.08)
                    r.lineWidth = p.title == "TMA" ? 1.2 : 1.6
                    if p.title != "TMA" { r.lineDashPattern = [6, 4] }
                }
                return r
            }
            if let l = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: l)
                r.lineCap = .round
                r.lineJoin = .round
                switch l.title {
                case "borde": r.strokeColor = UIColor.black.withAlphaComponent(0.55); r.lineWidth = 8
                case "ruta": r.strokeColor = UIColor(red: 0.93, green: 0.35, blue: 0.96, alpha: 1); r.lineWidth = 4.5
                case "actual": r.strokeColor = .white; r.lineWidth = 5
                case "volado": r.strokeColor = UIColor.systemGray; r.lineWidth = 3
                case "vector": r.strokeColor = UIColor(Tema.cian); r.lineWidth = 2.5
                case "fir": r.strokeColor = UIColor.systemGray; r.lineWidth = 1.2; r.lineDashPattern = [10, 6]
                case "llegada": r.strokeColor = .systemCyan; r.lineWidth = 3
                case "salida": r.strokeColor = .systemPink; r.lineWidth = 3
                case "via": r.strokeColor = UIColor.systemOrange.withAlphaComponent(0.6); r.lineWidth = 1.5; r.lineDashPattern = [2, 4]
                default: r.strokeColor = UIColor(Tema.cian).withAlphaComponent(0.85); r.lineWidth = 3
                }
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ m: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            func vista<V: MKAnnotationView>(_ id: String, _ t: V.Type) -> V {
                let v = (m.dequeueReusableAnnotationView(withIdentifier: id) as? V) ?? V(annotation: annotation, reuseIdentifier: id)
                v.annotation = annotation
                v.canShowCallout = false
                return v
            }
            switch annotation {
            case let a as AvionAnotado:
                let v = vista("avion", VistaAvion.self)
                v.actualizar(a, giro: m.camera.heading)
                return v
            case let p as PuntoAnotado:
                let v = vista("punto", VistaRotulada.self)
                v.poner(imagen: Dibujos.puntoDeRuta(p.esProximo, p.volado), texto: p.title, color: p.esProximo ? UIColor(Tema.cian) : .white, tam: 13, fondo: true)
                v.displayPriority = .required
                v.zPriority = .init(800) // abajo del avión
                return v
            case let l as LugarAnotado:
                let v = vista("lugar", VistaRotulada.self)
                v.poner(imagen: Dibujos.lugar(l.lugar), texto: l.lugar.codigo, color: Dibujos.color(l.lugar), tam: l.lugar.clase == .fix ? 9 : 11)
                v.displayPriority = l.lugar.controlado == true ? .defaultHigh : l.lugar.clase == .aerodromo ? .init(600) : .init(l.lugar.clase == .fix ? 200 : 400)
                v.zPriority = .defaultUnselected
                return v
            case let e as MetarAnotado:
                let v = vista("metar", VistaRotulada.self)
                v.poner(imagen: Dibujos.metar(TiempoEnElMapa.color(e.estacion)), texto: nil, color: .white, tam: 10)
                v.displayPriority = .required
                v.collisionMode = .none
                v.zPriority = .min
                return v
            case let n as NombreAnotado:
                let v = vista("nombre", VistaRotulada.self)
                v.poner(imagen: nil, texto: n.texto, color: Coordinador.claro(n.color), tam: 11, fondo: sobreClaro && n.anchoMaximo.isFinite)
                v.displayPriority = .init(300)
                return v
            case is ElegidoAnotado:
                let v = vista("elegido", VistaRotulada.self)
                v.poner(imagen: Dibujos.elegido, texto: nil, color: .white, tam: 10)
                v.displayPriority = .required
                v.collisionMode = .none
                return v
            default: return nil
            }
        }
    }
}

// MARK: - Anotaciones

final class PuntoAnotado: MKPointAnnotation {
    var esProximo = false
    var volado = false
}

final class LugarAnotado: NSObject, MKAnnotation {
    let lugar: Lugar
    let coordinate: CLLocationCoordinate2D
    init(_ l: Lugar) { lugar = l; coordinate = .init(latitude: l.lat, longitude: l.lon) }
}

final class MetarAnotado: NSObject, MKAnnotation {
    let estacion: TiempoEnElMapa.Estacion
    let coordinate: CLLocationCoordinate2D
    init(_ e: TiempoEnElMapa.Estacion, en p: Punto?) { estacion = e; coordinate = .init(latitude: p?.lat ?? e.lat, longitude: p?.lon ?? e.lon) }
}

final class NombreAnotado: MKPointAnnotation {
    var texto = ""
    var color = UIColor.white
    var anchoMaximo = Double.infinity
}

final class ElegidoAnotado: MKPointAnnotation {}

final class AvionAnotado: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    var title: String?
    var rumbo: Double?
    var esPropio = true
}

/// Un símbolo con su texto abajo.
final class VistaRotulada: MKAnnotationView {
    private let dibujo = UIImageView()
    private let rotulo = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        isUserInteractionEnabled = false
        addSubview(dibujo)
        rotulo.numberOfLines = 2
        rotulo.textAlignment = .center
        addSubview(rotulo)
        collisionMode = .rectangle
    }

    required init?(coder: NSCoder) { fatalError() }

    func poner(imagen: UIImage?, texto: String?, color: UIColor, tam: CGFloat, fondo: Bool = false) {
        dibujo.image = imagen
        let i = imagen?.size ?? .zero
        // El contorno oscuro: se lee sobre el fondo oscuro, el claro y las cartas.
        rotulo.attributedText = texto.map {
            NSAttributedString(string: $0, attributes: [
                .font: UIFont(name: "IBMPlexMono-SemiBold", size: tam) ?? .monospacedSystemFont(ofSize: tam, weight: .semibold),
                .foregroundColor: color, .strokeColor: UIColor.black.withAlphaComponent(0.85), .strokeWidth: fondo ? 0 : -3.5,
            ])
        }
        rotulo.backgroundColor = fondo && texto != nil ? UIColor(Tema.noche).withAlphaComponent(0.82) : .clear
        rotulo.layer.cornerRadius = fondo ? 4 : 0
        rotulo.clipsToBounds = fondo
        var t = texto == nil ? .zero : rotulo.sizeThatFits(CGSize(width: 220, height: 60))
        if fondo { t.width += 8; t.height += 2 }
        let ancho = max(i.width, t.width)
        // El centro de la vista es el símbolo: el texto cuelga hacia abajo.
        bounds = CGRect(x: 0, y: 0, width: ancho, height: i.height + t.height)
        dibujo.frame = CGRect(x: (ancho - i.width) / 2, y: 0, width: i.width, height: i.height)
        rotulo.frame = CGRect(x: (ancho - t.width) / 2, y: i.height, width: t.width, height: t.height)
        centerOffset = CGPoint(x: 0, y: imagen == nil ? 0 : t.height / 2)
    }
}

/// El avión propio (blanco, grande) o un tráfico (ámbar, chico, con matrícula y altura).
final class VistaAvion: MKAnnotationView {
    private let imagen = UIImageView()
    private let rotulo = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        isUserInteractionEnabled = false
        frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        imagen.frame = bounds
        imagen.contentMode = .center
        addSubview(imagen)
        rotulo.font = UIFont(name: "IBMPlexMono-SemiBold", size: 10) ?? .systemFont(ofSize: 10, weight: .semibold)
        rotulo.textColor = UIColor(Tema.aviso)
        rotulo.shadowColor = .black
        rotulo.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(rotulo)
        displayPriority = .required
        collisionMode = .none
    }

    required init?(coder: NSCoder) { fatalError() }

    /// `giro` es hacia dónde mira el mapa: con la derrota arriba, el avión apunta hacia arriba.
    func actualizar(_ a: AvionAnotado, giro: Double) {
        imagen.image = a.esPropio ? Dibujos.avionPropio : Dibujos.avionAjeno
        imagen.transform = CGAffineTransform(rotationAngle: CGFloat(((a.rumbo ?? giro) - giro - 90) * .pi / 180))
        zPriority = a.esPropio ? .max : .defaultSelected
        rotulo.text = a.esPropio ? nil : a.title
        rotulo.sizeToFit()
        rotulo.center = CGPoint(x: bounds.midX, y: bounds.maxY)
    }
}

/// Los símbolos, dibujados una vez.
enum Dibujos {
    private static var guardados: [String: UIImage] = [:]

    private static func una(_ clave: String, _ hacer: () -> UIImage) -> UIImage {
        if let i = guardados[clave] { return i }
        let i = hacer()
        guardados[clave] = i
        return i
    }

    private static func avion(_ tam: CGFloat, _ color: UIColor) -> UIImage {
        let s = UIImage(systemName: "airplane", withConfiguration: UIImage.SymbolConfiguration(pointSize: tam, weight: .bold))!
        let borde: CGFloat = 2
        return UIGraphicsImageRenderer(size: CGSize(width: s.size.width + 2 * borde, height: s.size.height + 2 * borde)).image { _ in
            let negro = s.withTintColor(UIColor.black.withAlphaComponent(0.8), renderingMode: .alwaysOriginal)
            for k in 0..<8 {
                let a = CGFloat(k) * .pi / 4
                negro.draw(at: CGPoint(x: borde + borde * cos(a), y: borde + borde * sin(a)))
            }
            s.withTintColor(color, renderingMode: .alwaysOriginal).draw(at: CGPoint(x: borde, y: borde))
        }
    }

    static var avionPropio: UIImage { una("propio") { avion(30, .white) } }
    static var avionAjeno: UIImage { una("ajeno") { avion(17, UIColor(Tema.aviso)) } }

    static func color(_ l: Lugar) -> UIColor {
        switch l.clase {
        case .aerodromo: l.controlado == true ? UIColor(red: 0.55, green: 0.80, blue: 1, alpha: 1) : UIColor(white: 0.92, alpha: 1)
        case .radioayuda: .systemMint
        case .vfr: .systemOrange
        default: UIColor(white: 0.75, alpha: 1)
        }
    }

    /// Aeródromo: círculo (lleno si es controlado); radioayuda: hexágono; punto VFR: rombo; fix: triángulo.
    static func lugar(_ l: Lugar) -> UIImage {
        let lleno = l.controlado == true
        return una("\(l.clase.rawValue)-\(lleno)") {
            let t: CGFloat = l.clase == .fix ? 8 : lleno ? 14 : 11
            return UIGraphicsImageRenderer(size: CGSize(width: t + 4, height: t + 4)).image { ctx in
                let r = CGRect(x: 2, y: 2, width: t, height: t)
                let lados: Int = switch l.clase { case .radioayuda: 6; case .vfr: 4; case .fix: 3; default: 0 }
                let f = lados == 0 ? UIBezierPath(ovalIn: r) : poligono(lados, r)
                UIColor.black.withAlphaComponent(0.7).setStroke()
                f.lineWidth = 4
                f.stroke()
                let c = color(l)
                (lleno || l.clase == .vfr ? c : UIColor.black.withAlphaComponent(0.55)).setFill()
                f.fill()
                c.setStroke()
                f.lineWidth = 2
                f.stroke()
            }
        }
    }

    private static func poligono(_ n: Int, _ r: CGRect) -> UIBezierPath {
        let p = UIBezierPath()
        for k in 0..<n {
            let a = -CGFloat.pi / 2 + CGFloat(k) * 2 * .pi / CGFloat(n)
            let q = CGPoint(x: r.midX + r.width / 2 * cos(a), y: r.midY + r.height / 2 * sin(a))
            k == 0 ? p.move(to: q) : p.addLine(to: q)
        }
        p.close()
        return p
    }

    static func puntoDeRuta(_ proximo: Bool, _ volado: Bool) -> UIImage {
        una("ruta-\(proximo)-\(volado)") {
            let t: CGFloat = proximo ? 18 : 14
            return UIGraphicsImageRenderer(size: CGSize(width: t, height: t)).image { _ in
                let f = UIBezierPath(ovalIn: CGRect(x: 2, y: 2, width: t - 4, height: t - 4))
                (volado ? UIColor.systemGray : proximo ? UIColor(Tema.cian) : .white).setFill()
                f.fill()
                UIColor.black.setStroke()
                f.lineWidth = 2
                f.stroke()
            }
        }
    }

    /// Un aro del color de la categoría, alrededor del aeródromo.
    static func metar(_ c: UIColor) -> UIImage {
        una("metar-\(c.description)") {
            UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { _ in
                let f = UIBezierPath(ovalIn: CGRect(x: 3, y: 3, width: 24, height: 24))
                c.withAlphaComponent(0.25).setFill()
                f.fill()
                c.setStroke()
                f.lineWidth = 3
                f.stroke()
            }
        }
    }

    static var elegido: UIImage {
        una("elegido") {
            UIGraphicsImageRenderer(size: CGSize(width: 46, height: 46)).image { _ in
                let f = UIBezierPath(ovalIn: CGRect(x: 3, y: 3, width: 40, height: 40))
                UIColor(Tema.cian).setStroke()
                f.lineWidth = 2.5
                f.setLineDash([6, 4], count: 2, phase: 0)
                f.stroke()
            }
        }
    }
}
