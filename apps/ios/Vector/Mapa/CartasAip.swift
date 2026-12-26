import Foundation
import MapKit

/// Una carta del AIP como capa del mapa, contra `/api/cartas/<capa>/<z>/<x>/<y>`.
///
/// Cada tesela que se mira o se baja queda en el teléfono (Caches/cartas/<airac>/…): sin señal se
/// ve lo guardado. Un ciclo AIRAC nuevo cambia la carpeta, así que nunca se mezcla con el viejo.
final class CapaCarta: CapaDeTeselas {
    let carta: DatosVuelo.Carta
    let airac: String

    init(_ carta: DatosVuelo.Carta, airac: String) {
        self.carta = carta
        self.airac = airac
        let l = carta.limites
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: l[1][0], longitude: l[0][1]))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: l[0][0], longitude: l[1][1]))
        // Más cerca que el último nivel, se agranda.
        super.init(id: "\(carta.id)-\(airac)", zoomMinimo: carta.zoomMinimo, zoomNativo: carta.zoomNativo, nitidez: 1,
                   limites: MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)))
    }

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

    override func leer(_ z: Int, _ x: Int, _ y: Int, _ variante: String) async -> Leida {
        let archivo = Self.archivo(carta.id, airac: airac, z: z, x: x, y: y)
        if let d = try? Data(contentsOf: archivo), let i = Self.decodificar(d) { return .imagen(i) }
        guard let (d, r) = try? await URLSession.shared.data(from: Self.url(carta.id, airac: airac, z: z, x: x, y: y)) else { return .fallo }
        // 404 es "la carta no llega hasta ahí", no una falla.
        switch (r as? HTTPURLResponse)?.statusCode {
        case 404: return .noHay
        case 200:
            guard let i = Self.decodificar(d) else { return .fallo }
            Self.guardar(d, en: archivo)
            return .imagen(i)
        default: return .fallo
        }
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

    /// Cuántas de la ruta ya están en el teléfono (o se sabe que la carta no llega), mirando los archivos.
    static func guardadas(_ cartas: DatosVuelo.Cartas, _ puntos: [Punto]) -> (Int, Int) {
        let todas = cartas.capas.flatMap { c in teselasDeRuta(c, puntos).map { archivo(c.id, airac: cartas.airac, z: $0.z, x: $0.x, y: $0.y) } }
        let hay = todas.filter { FileManager.default.fileExists(atPath: $0.path) || FileManager.default.fileExists(atPath: $0.appendingPathExtension("no").path) }
        return (hay.count, todas.count)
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
                if codigo == 404 { guardar(Data(), en: archivo.appendingPathExtension("no")) }
                if codigo == 200 || codigo == 404 { listas += 1 }
            }
            if i % 20 == 0 || i == todas.count - 1 { await progreso(i + 1, todas.count) }
        }
        return (listas, todas.count)
    }
}
