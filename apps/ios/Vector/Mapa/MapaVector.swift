import MapKit
import SwiftUI

/// El mapa de Vector: `MKMapView`, porque el `Map` de SwiftUI no acepta capas de teselas (las
/// cartas del AIP). Lo usan el Mapa (preparar) y la pantalla de vuelo.
///
/// Dibuja, de abajo hacia arriba: la carta elegida, los espacios aéreos, la ruta (punteada, con
/// sus puntos), la estela del vuelo, el tráfico y el avión. Con `seguir`, centra el avión a la
/// `distancia` (metros de cámara); si el piloto mueve el mapa con el dedo, deja de seguir.
struct MapaVector: UIViewRepresentable {
    var ruta: [PuntoRuta] = []
    var proximo: Int? = nil
    var estela: [CLLocationCoordinate2D] = []
    var avion: (lat: Double, lon: Double, rumbo: Double?)? = nil
    var trafico: [Trafico.Avion] = []
    var carta: DatosVuelo.Carta? = nil
    var airac: String = ""
    var espacios: [DatosVuelo.Espacio] = []
    @Binding var seguir: Bool
    @Binding var distancia: Double
    /// Cambiarlo encuadra la ruta (al escribirla o cargarla).
    var encuadre: Int = 0

    func makeCoordinator() -> Coordinador { Coordinador(self) }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.overrideUserInterfaceStyle = .dark
        m.pointOfInterestFilter = .excludingAll
        m.showsCompass = false
        m.showsScale = true
        m.isRotateEnabled = false
        m.isPitchEnabled = false
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        m.preferredConfiguration = config
        m.setRegion(MKCoordinateRegion(center: .init(latitude: -34.6, longitude: -58.6), latitudinalMeters: 120_000, longitudinalMeters: 120_000), animated: false)
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        let c = context.coordinator
        c.padre = self
        c.ponerCarta(m, carta, airac)
        c.ponerEspacios(m, espacios)
        c.ponerRuta(m, ruta, proximo)
        c.ponerEstela(m, estela)
        c.ponerTrafico(m, trafico)
        c.ponerAvion(m, avion)
        if encuadre != c.encuadreVisto {
            c.encuadreVisto = encuadre
            c.encuadrar(m, ruta)
        } else if seguir, let a = avion {
            c.centrar(m, .init(latitude: a.lat, longitude: a.lon), distancia)
        } else if abs(distancia - c.distanciaVista) > 1 {
            // + y − sin seguir: el zoom alrededor de lo que se está mirando.
            c.centrar(m, m.centerCoordinate, distancia)
        }
    }

    final class Coordinador: NSObject, MKMapViewDelegate {
        var padre: MapaVector
        var encuadreVisto = 0
        var distanciaVista: Double = 0
        private var capaCarta: CapaCarta?
        private var espaciosVistos: [String] = []
        private var poligonos: [MKPolygon] = []
        private var rutaVista: [PuntoRuta] = []
        private var proximoVisto: Int?
        private var lineaRuta: MKPolyline?
        private var puntos: [PuntoAnotado] = []
        private var lineaEstela: MKPolyline?
        private var estelaVista = 0
        private var traficoVisto: [String: AvionAnotado] = [:]
        private var propio: AvionAnotado?
        private var moviendoYo = false
        private var porGesto = false

        init(_ p: MapaVector) { padre = p }

        // MARK: capas

        func ponerCarta(_ m: MKMapView, _ carta: DatosVuelo.Carta?, _ airac: String) {
            if capaCarta?.carta.id == carta?.id && capaCarta?.airac == airac { return }
            if let c = capaCarta { m.removeOverlay(c) }
            capaCarta = nil
            if let carta {
                let c = CapaCarta(carta, airac: airac)
                m.insertOverlay(c, at: 0, level: .aboveRoads)
                capaCarta = c
            }
        }

        func ponerEspacios(_ m: MKMapView, _ espacios: [DatosVuelo.Espacio]) {
            let ids = espacios.map(\.id)
            if ids == espaciosVistos { return }
            espaciosVistos = ids
            m.removeOverlays(poligonos)
            poligonos = espacios.compactMap { e in
                guard e.poligono.count >= 3 else { return nil }
                let interiores = e.huecos.map { h in MKPolygon(coordinates: h.map { .init(latitude: $0[0], longitude: $0[1]) }, count: h.count) }
                let p = MKPolygon(coordinates: e.poligono.map { .init(latitude: $0[0], longitude: $0[1]) }, count: e.poligono.count, interiorPolygons: interiores)
                p.title = e.tipo
                return p
            }
            m.addOverlays(poligonos, level: .aboveRoads)
        }

        func ponerRuta(_ m: MKMapView, _ ruta: [PuntoRuta], _ proximo: Int?) {
            if ruta == rutaVista && proximo == proximoVisto { return }
            rutaVista = ruta
            proximoVisto = proximo
            if let l = lineaRuta { m.removeOverlay(l) }
            m.removeAnnotations(puntos)
            lineaRuta = nil
            puntos = []
            guard !ruta.isEmpty else { return }
            if ruta.count > 1 {
                let l = MKPolyline(coordinates: ruta.map { .init(latitude: $0.lat, longitude: $0.lon) }, count: ruta.count)
                l.title = "ruta"
                m.addOverlay(l, level: .aboveLabels)
                lineaRuta = l
            }
            puntos = ruta.enumerated().map { i, p in
                let a = PuntoAnotado()
                a.coordinate = .init(latitude: p.lat, longitude: p.lon)
                a.title = p.codigo.contains("/") ? nil : p.codigo
                a.esProximo = i == proximo
                return a
            }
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
                    m.addAnnotation(n)
                    return n
                }()
                a.coordinate = .init(latitude: t.lat, longitude: t.lon)
                a.rumbo = t.track
                a.title = [t.r ?? t.vuelo, t.altFt.map { "\(Formato.entero(Int(($0 / 100).rounded()) * 100)) ft" }].compactMap { $0 }.joined(separator: " · ")
                (m.view(for: a) as? VistaAvion)?.actualizar(a)
            }
        }

        func ponerAvion(_ m: MKMapView, _ avion: (lat: Double, lon: Double, rumbo: Double?)?) {
            guard let avion else {
                if let p = propio { m.removeAnnotation(p); propio = nil }
                return
            }
            let a = propio ?? {
                let n = AvionAnotado()
                n.esPropio = true
                propio = n
                m.addAnnotation(n)
                return n
            }()
            a.coordinate = .init(latitude: avion.lat, longitude: avion.lon)
            a.rumbo = avion.rumbo
            (m.view(for: a) as? VistaAvion)?.actualizar(a)
        }

        // MARK: cámara

        func centrar(_ m: MKMapView, _ c: CLLocationCoordinate2D, _ distancia: Double) {
            moviendoYo = true
            distanciaVista = distancia
            let cam = MKMapCamera(lookingAtCenter: c, fromDistance: distancia, pitch: 0, heading: 0)
            m.setCamera(cam, animated: true)
        }

        func encuadrar(_ m: MKMapView, _ ruta: [PuntoRuta]) {
            guard !ruta.isEmpty else { return }
            var r = MKMapRect.null
            for p in ruta {
                let q = MKMapPoint(.init(latitude: p.lat, longitude: p.lon))
                r = r.union(MKMapRect(x: q.x, y: q.y, width: 1, height: 1))
            }
            moviendoYo = true
            m.setVisibleMapRect(r, edgePadding: UIEdgeInsets(top: 70, left: 40, bottom: 30, right: 60), animated: true)
        }

        func mapView(_ m: MKMapView, regionWillChangeAnimated animated: Bool) {
            // Un gesto del piloto (no un `setCamera` nuestro) suelta el seguimiento.
            let gesto = m.subviews.first?.gestureRecognizers?.contains { $0.state == .began || $0.state == .changed } ?? false
            porGesto = gesto
            if gesto && padre.seguir {
                DispatchQueue.main.async { self.padre.seguir = false }
            }
        }

        func mapView(_ m: MKMapView, regionDidChangeAnimated animated: Bool) {
            if porGesto {
                let d = m.camera.centerCoordinateDistance
                distanciaVista = d
                DispatchQueue.main.async { self.padre.distancia = d }
            }
            porGesto = false
            moviendoYo = false
        }

        // MARK: dibujo

        func mapView(_ m: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let t = overlay as? MKTileOverlay {
                let r = MKTileOverlayRenderer(tileOverlay: t)
                r.alpha = 0.9
                return r
            }
            if let p = overlay as? MKPolygon {
                let r = MKPolygonRenderer(polygon: p)
                let color: UIColor = p.title == "TMA" ? .systemBlue : p.title == "CTR" ? .systemPink : .systemPurple
                r.strokeColor = color.withAlphaComponent(0.8)
                r.fillColor = color.withAlphaComponent(0.06)
                r.lineWidth = p.title == "TMA" ? 1 : 1.5
                return r
            }
            if let l = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: l)
                if l.title == "ruta" {
                    r.strokeColor = UIColor.white.withAlphaComponent(0.8)
                    r.lineWidth = 2.5
                    r.lineDashPattern = [8, 6]
                } else {
                    r.strokeColor = UIColor(Tema.cian)
                    r.lineWidth = 4
                    r.lineCap = .round
                    r.lineJoin = .round
                }
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ m: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let a = annotation as? AvionAnotado {
                let v = (m.dequeueReusableAnnotationView(withIdentifier: "avion") as? VistaAvion) ?? VistaAvion(annotation: a, reuseIdentifier: "avion")
                v.annotation = a
                v.actualizar(a)
                return v
            }
            if let p = annotation as? PuntoAnotado {
                let v = m.dequeueReusableAnnotationView(withIdentifier: "punto") ?? MKAnnotationView(annotation: p, reuseIdentifier: "punto")
                v.annotation = p
                let tam: CGFloat = 10
                let img = UIGraphicsImageRenderer(size: CGSize(width: tam, height: tam)).image { ctx in
                    (p.esProximo ? UIColor(Tema.cian) : .white).setFill()
                    ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: tam, height: tam))
                }
                v.image = img
                v.canShowCallout = true
                v.displayPriority = .required
                // El código abajo del punto.
                v.subviews.forEach { $0.removeFromSuperview() }
                if let t = p.title {
                    let l = UILabel()
                    l.text = t
                    l.font = .systemFont(ofSize: 11, weight: .bold)
                    l.textColor = .white
                    l.shadowColor = .black
                    l.shadowOffset = CGSize(width: 0, height: 1)
                    l.sizeToFit()
                    l.center = CGPoint(x: tam / 2, y: tam + 9)
                    v.addSubview(l)
                }
                return v
            }
            return nil
        }
    }
}

final class PuntoAnotado: MKPointAnnotation {
    var esProximo = false
}

final class AvionAnotado: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    var title: String?
    var rumbo: Double?
    var esPropio = true
}

/// El avión propio (blanco, grande) o un tráfico (ámbar, chico, con matrícula y altitud).
final class VistaAvion: MKAnnotationView {
    private let imagen = UIImageView()
    private let rotulo = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 34, height: 34)
        imagen.frame = bounds
        imagen.contentMode = .center
        addSubview(imagen)
        rotulo.font = .systemFont(ofSize: 10, weight: .semibold)
        rotulo.textColor = UIColor(Tema.aviso)
        rotulo.shadowColor = .black
        rotulo.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(rotulo)
        displayPriority = .required
        collisionMode = .circle
    }

    required init?(coder: NSCoder) { fatalError() }

    func actualizar(_ a: AvionAnotado) {
        let tam: CGFloat = a.esPropio ? 26 : 17
        let conf = UIImage.SymbolConfiguration(pointSize: tam, weight: .bold)
        imagen.image = UIImage(systemName: "airplane", withConfiguration: conf)?
            .withTintColor(a.esPropio ? .white : UIColor(Tema.aviso), renderingMode: .alwaysOriginal)
        imagen.layer.shadowColor = UIColor.black.cgColor
        imagen.layer.shadowOpacity = 0.7
        imagen.layer.shadowRadius = 2
        imagen.layer.shadowOffset = .zero
        imagen.transform = CGAffineTransform(rotationAngle: CGFloat(((a.rumbo ?? 0) - 90) * .pi / 180))
        zPriority = a.esPropio ? .max : .defaultUnselected
        rotulo.text = a.esPropio ? nil : a.title
        rotulo.sizeToFit()
        rotulo.center = CGPoint(x: bounds.midX, y: bounds.maxY + 4)
    }
}
