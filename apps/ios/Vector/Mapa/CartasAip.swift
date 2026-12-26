import Foundation
import MapKit

/// Una carta del AIP como capa del mapa (`MKTileOverlay`), contra `/api/cartas/<capa>/<z>/<x>/<y>`.
///
/// Cada tesela que se mira o se baja queda en el teléfono (Caches/cartas/<airac>/…): sin señal se
/// ve lo guardado. Un ciclo AIRAC nuevo cambia la carpeta, así que nunca se mezcla con el viejo.
final class CapaCarta: MKTileOverlay {
    let carta: DatosVuelo.Carta
    let airac: String

    init(_ carta: DatosVuelo.Carta, airac: String) {
        self.carta = carta
        self.airac = airac
        let l = carta.limites
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: l[1][0], longitude: l[0][1]))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: l[0][0], longitude: l[1][1]))
        limites = MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        minimumZ = carta.zoomMinimo
        // Más cerca, MapKit agranda las del último nivel.
        maximumZ = carta.zoomNativo
        tileSize = CGSize(width: 256, height: 256)
    }

    private let limites: MKMapRect
    override var boundingMapRect: MKMapRect { limites }

    /// Con el backend falso no hay cartas: VECTOR_CARTAS_URL toma las publicadas.
    private static var origen: URL { Config.desarrollo("VECTOR_CARTAS_URL").flatMap(URL.init(string:)) ?? Config.web }

    static func url(_ carta: String, airac: String, z: Int, x: Int, y: Int) -> URL {
        var c = URLComponents(url: origen.appending(path: "api/cartas/\(carta)/\(z)/\(x)/\(y)"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "airac", value: airac)]
        return c.url!
    }

    static func archivo(_ carta: String, airac: String, z: Int, x: Int, y: Int) -> URL {
        URL.cachesDirectory.appending(path: "cartas/\(airac)/\(carta)/\(z)/\(x)/\(y).webp")
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let archivo = Self.archivo(carta.id, airac: airac, z: path.z, x: path.x, y: path.y)
        if let d = try? Data(contentsOf: archivo) { return result(d, nil) }
        let url = Self.url(carta.id, airac: airac, z: path.z, x: path.x, y: path.y)
        URLSession.shared.dataTask(with: url) { d, r, _ in
            guard let d, (r as? HTTPURLResponse)?.statusCode == 200 else { return result(nil, nil) }
            Self.guardar(d, en: archivo)
            result(d, nil)
        }.resume()
    }

    static func guardar(_ d: Data, en archivo: URL) {
        try? FileManager.default.createDirectory(at: archivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: archivo, options: .atomic)
    }

    /// Las teselas que cubren la ruta, con un margen (`teselasDeRuta` de `lib/cartas-aip.ts`).
    static func teselasDeRuta(_ carta: DatosVuelo.Carta, _ puntos: [Punto], margenNm: Double = 5, maximo: Int = 1500) -> [(z: Int, x: Int, y: Int)] {
        let latMin = carta.limites[0][0], lonMin = carta.limites[0][1], latMax = carta.limites[1][0], lonMax = carta.limites[1][1]
        func aTesela(_ lat: Double, _ lon: Double, _ z: Int) -> (Int, Int) {
            let n = pow(2.0, Double(z))
            let x = Int(floor((lon + 180) / 360 * n))
            let r = lat * .pi / 180
            let y = Int(floor((1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * n))
            let tope = Int(n) - 1
            return (min(tope, max(0, x)), min(tope, max(0, y)))
        }
        var vistas = Set<String>()
        var out: [(Int, Int, Int)] = []
        guard !puntos.isEmpty else { return [] }
        for z in carta.zoomMinimo...max(carta.zoomMinimo, carta.zoomNativo) {
            for i in 0..<puntos.count {
                let a = puntos[i], b = puntos[min(i + 1, puntos.count - 1)]
                let pasos = max(1, Int(ceil(hypot(b.lat - a.lat, (b.lon - a.lon) * cos(a.lat * .pi / 180)) * 60)))
                for k in 0...pasos {
                    let lat = a.lat + (b.lat - a.lat) * Double(k) / Double(pasos)
                    let lon = a.lon + (b.lon - a.lon) * Double(k) / Double(pasos)
                    let dLat = margenNm / 60, dLon = margenNm / (60 * cos(lat * .pi / 180))
                    let s = max(latMin, lat - dLat), nn = min(latMax, lat + dLat)
                    let w = max(lonMin, lon - dLon), e = min(lonMax, lon + dLon)
                    if s > nn || w > e { continue }
                    let (x0, y0) = aTesela(nn, w, z), (x1, y1) = aTesela(s, e, z)
                    for x in x0...max(x0, x1) {
                        for y in y0...max(y0, y1) where vistas.insert("\(z)/\(x)/\(y)").inserted {
                            out.append((z, x, y))
                            if out.count >= maximo { return out }
                        }
                    }
                }
            }
        }
        return out
    }

    /// Baja las teselas de la ruta que no están guardadas. Devuelve cuántas quedaron en el teléfono y cuántas eran.
    static func guardarParaVolar(_ cartas: DatosVuelo.Cartas, _ puntos: [Punto], progreso: @escaping @MainActor (Int, Int) -> Void) async -> (Int, Int) {
        let todas = cartas.capas.flatMap { c in teselasDeRuta(c, puntos).map { (c.id, $0.z, $0.x, $0.y) } }
        var listas = 0
        for (i, t) in todas.enumerated() {
            let archivo = archivo(t.0, airac: cartas.airac, z: t.1, x: t.2, y: t.3)
            if FileManager.default.fileExists(atPath: archivo.path) {
                listas += 1
            } else if let (d, r) = try? await URLSession.shared.data(from: url(t.0, airac: cartas.airac, z: t.1, x: t.2, y: t.3)) {
                // 404 = fuera de la carta: no hay nada que guardar, cuenta como lista.
                let codigo = (r as? HTTPURLResponse)?.statusCode
                if codigo == 200 { guardar(d, en: archivo) }
                if codigo == 200 || codigo == 404 { listas += 1 }
            }
            if i % 20 == 0 || i == todas.count - 1 { await progreso(i + 1, todas.count) }
        }
        return (listas, todas.count)
    }
}
