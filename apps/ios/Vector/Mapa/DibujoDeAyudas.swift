import MapKit
import UIKit

/// Lo que la 0.15 dibuja sobre el mapa: el circuito de tránsito, hasta dónde se llega planeando y dónde empezar a
/// bajar. Cada cosa se rehace sólo si cambió.
@MainActor
final class DibujoDeAyudas {
    private var piernas: [Circuito.Pierna] = []
    private var lineas: [MKPolyline] = []
    private var nombres: [NombreAnotado] = []
    private var conNombres = false
    private var alcance: Planeo.Alcance?
    private var borde: MKPolygon?
    private var bajar: Punto?
    private var marca: NombreAnotado?

    private static func c(_ p: Punto) -> CLLocationCoordinate2D { .init(latitude: p.lat, longitude: p.lon) }

    /// A esa parte de la pierna: el nombre primero y la flecha después, sin taparse.
    private static func en(_ p: Circuito.Pierna, _ k: Double) -> Punto {
        Punto(lat: p.desde.lat + (p.hasta.lat - p.desde.lat) * k, lon: p.desde.lon + (p.hasta.lon - p.desde.lon) * k)
    }

    private static func cartel(_ t: String, _ p: Punto) -> NombreAnotado {
        let a = NombreAnotado()
        a.coordinate = c(p); a.texto = t; a.color = .white; a.firme = true
        return a
    }

    func poner(_ m: MKMapView, piernas nuevas: [Circuito.Pierna], alcance otro: Planeo.Alcance?, bajar ahi: Punto?, rumbo: (Double, Punto) -> String) {
        // De lejos el circuito es un garabato: sin los nombres.
        let ancho = Double(m.visibleMapRect.width) / MKMapPointsPerMeterAtLatitude(m.centerCoordinate.latitude)
        let quiere = ancho > 0 && ancho < 14_000
        if nuevas != piernas {
            m.removeOverlays(lineas)
            piernas = nuevas
            lineas = []
            var vivas: [MKPolyline] = [], abajo: [MKPolyline] = []
            func linea(_ p: [Punto]) {
                for (t, donde) in [("circuitoBorde", 0), ("circuito", 1)] {
                    let l = MKPolyline(coordinates: p.map(Self.c), count: p.count)
                    l.title = t
                    if donde == 0 { abajo.append(l) } else { vivas.append(l) }
                }
            }
            if let p = piernas.first { linea([p.desde] + piernas.map(\.hasta)) }
            // La flecha de para dónde se vuela.
            for p in piernas {
                let medio = Self.en(p, 0.72)
                linea([Nav.puntoDesde(medio, p.rumboT + 150, 0.13), medio, Nav.puntoDesde(medio, p.rumboT - 150, 0.13)])
            }
            lineas = abajo + vivas
            m.addOverlays(lineas, level: .aboveLabels)
            m.removeAnnotations(nombres); nombres = []; conNombres = false
        }
        if quiere != conNombres {
            m.removeAnnotations(nombres)
            conNombres = quiere
            nombres = quiere ? piernas.map { p in
                Self.cartel("\(p.nombre) \(rumbo(p.rumboT, p.desde))", Self.en(p, 0.3))
            } : []
            m.addAnnotations(nombres)
        }
        if otro != alcance {
            alcance = otro
            let viejo = borde
            borde = otro.map { a in
                let p = MKPolygon(coordinates: a.borde.map(Self.c), count: a.borde.count)
                p.title = a.completo ? "planeo" : "planeoIncompleto"
                return p
            }
            if let borde { m.addOverlay(borde, level: .aboveLabels) }
            if let viejo { m.removeOverlay(viejo) }
        }
        // El punto de bajada se corre un poco con cada lectura: menos de 0,2 NM no se nota.
        if let a = ahi, let b = bajar, Nav.distanciaNm(a, b) < 0.2 { return }
        guard ahi != bajar else { return }
        bajar = ahi
        if let x = marca { m.removeAnnotation(x) }
        marca = ahi.map { Self.cartel("▼ Bajar", $0) }
        if let marca { m.addAnnotation(marca) }
    }

    static func pintar(_ l: MKPolyline, _ r: MKPolylineRenderer) -> Bool {
        switch l.title {
        case "circuitoBorde": r.strokeColor = UIColor.black.withAlphaComponent(0.6); r.lineWidth = 7
        case "circuito": r.strokeColor = .white; r.lineWidth = 3.5
        default: return false
        }
        return true
    }

    static func pintar(_ p: MKPolygon, _ r: MKPolygonRenderer) -> Bool {
        guard p.title == "planeo" || p.title == "planeoIncompleto" else { return false }
        let entero = p.title == "planeo"
        r.strokeColor = entero ? .systemGreen : .systemGray
        r.fillColor = UIColor.systemGreen.withAlphaComponent(entero ? 0.07 : 0)
        r.lineWidth = 2.5
        if !entero { r.lineDashPattern = [8, 6] }
        return true
    }
}
