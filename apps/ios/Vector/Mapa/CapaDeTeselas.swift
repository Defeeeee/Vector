import ImageIO
import MapKit

/// Una capa de imágenes sobre el mapa (cartas del AIP, nubes, terreno), dibujada por nosotros.
///
/// `MKTileOverlayRenderer` deja el lugar **vacío** hasta que llega la tesela del zoom nuevo, y la vuelve a
/// leer y a decodificar en cada cambio: la carta desaparecía y volvía con cada pellizco. Acá, mientras la del
/// zoom justo no está, se dibuja lo que haya en memoria de otro zoom (más borroso), y se cambia al llegar.
class CapaDeTeselas: NSObject, MKOverlay {
    enum Leida { case imagen(CGImage), noHay, fallo }

    let id: String
    let zoomMinimo: Int
    let zoomNativo: Int
    /// Niveles de más para que se lea en una pantalla retina.
    let nitidez: Int
    let boundingMapRect: MKMapRect
    var coordinate: CLLocationCoordinate2D { MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate }

    init(id: String, zoomMinimo: Int, zoomNativo: Int, nitidez: Int = 0, limites: MKMapRect = .world) {
        self.id = id; self.zoomMinimo = zoomMinimo; self.zoomNativo = zoomNativo; self.nitidez = nitidez; boundingMapRect = limites
    }

    /// Lo que cambia la imagen sin cambiar de lugar (la altitud del terreno). Se lee desde cualquier hilo.
    var variante: String { "" }
    func leer(_ z: Int, _ x: Int, _ y: Int, _ variante: String) async -> Leida { .noHay }
    /// Donde no hay nada que mostrar todavía. nil = se ve el mapa.
    var vacio: CGImage? { nil }

    // MARK: la memoria, una para todas

    final class Tesela { let imagen: CGImage?; init(_ i: CGImage?) { imagen = i } }
    private static let memoria: NSCache<NSString, Tesela> = { let c = NSCache<NSString, Tesela>(); c.totalCostLimit = 160 << 20; return c }()
    private let candado = NSLock()
    private var pidiendo: Set<String> = []
    private var fallidas: [String: Date] = [:]

    func enMemoria(_ z: Int, _ x: Int, _ y: Int, _ v: String) -> Tesela? { Self.memoria.object(forKey: "\(id)|\(v)|\(z)/\(x)/\(y)" as NSString) }

    /// La pide si no está ni se está pidiendo; `lista` se llama sólo si cambió algo.
    func pedir(_ z: Int, _ x: Int, _ y: Int, _ v: String, lista: @escaping () -> Void) {
        let clave = "\(id)|\(v)|\(z)/\(x)/\(y)"
        guard Self.memoria.object(forKey: clave as NSString) == nil else { return }
        let va = candado.withLock {
            // Sin señal, no se insiste con la misma en cada dibujo.
            if let f = fallidas[clave], Date.now.timeIntervalSince(f) < 20 { return false }
            return pidiendo.insert(clave).inserted
        }
        guard va else { return }
        Task.detached(priority: .userInitiated) { [self] in
            let r = await leer(z, x, y, v)
            candado.withLock {
                pidiendo.remove(clave)
                if case .fallo = r { fallidas[clave] = .now } else { fallidas[clave] = nil }
            }
            switch r {
            case .imagen(let i): Self.memoria.setObject(Tesela(i), forKey: clave as NSString, cost: i.bytesPerRow * i.height); lista()
            case .noHay: Self.memoria.setObject(Tesela(nil), forKey: clave as NSString, cost: 64); lista()
            case .fallo: break
            }
        }
    }

    /// Decodificada acá, no al dibujar.
    static func decodificar(_ d: Data) -> CGImage? {
        guard let f = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(f, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Una de 256 × 256 pintada píxel por píxel.
    static func pintar(_ color: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> CGImage? {
        guard let c = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 1024, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let m = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for y in 0..<256 {
            for x in 0..<256 {
                let q = color(x, y), o = y * 1024 + x * 4
                m[o] = q.0; m[o + 1] = q.1; m[o + 2] = q.2; m[o + 3] = q.3
            }
        }
        return c.makeImage()
    }
}

final class DibujoDeTeselas: MKOverlayRenderer {
    private let capa: CapaDeTeselas
    private let candado = NSLock()
    private var pendiente = MKMapRect.null

    init(_ capa: CapaDeTeselas) { self.capa = capa; super.init(overlay: capa) }

    private static let mundo = MKMapSize.world.width
    private static func lugar(_ z: Int, _ x: Int, _ y: Int) -> MKMapRect {
        let l = mundo / Double(1 << z)
        return MKMapRect(x: Double(x) * l, y: Double(y) * l, width: l, height: l)
    }

    private func nivel(_ e: MKZoomScale) -> Int { Int((log2(Self.mundo * Double(e) / 256)).rounded()) }

    override func canDraw(_ r: MKMapRect, zoomScale: MKZoomScale) -> Bool { nivel(zoomScale) + capa.nitidez >= capa.zoomMinimo }

    override func draw(_ r: MKMapRect, zoomScale: MKZoomScale, in g: CGContext) {
        let z = min(capa.zoomNativo, nivel(zoomScale) + capa.nitidez)
        guard z >= capa.zoomMinimo else { return }
        let v = capa.variante, visto = r.intersection(capa.boundingMapRect)
        guard !visto.isNull, visto.width > 0 else { return }
        let l = Self.mundo / Double(1 << z), tope = (1 << z) - 1
        g.interpolationQuality = .medium
        // Sin suavizar los bordes: entre dos teselas quedaba una línea.
        g.setShouldAntialias(false)
        for y in max(0, Int(visto.minY / l))...min(tope, Int(visto.maxY / l)) {
            for x in max(0, Int(visto.minX / l))...min(tope, Int(visto.maxX / l)) {
                let aca = Self.lugar(z, x, y)
                guard aca.intersects(visto) else { continue }
                if capa.enMemoria(z, x, y, v) == nil {
                    capa.pedir(z, x, y, v) { [weak self] in self?.redibujar(aca) }
                }
                // La de más arriba, para que alejarse tampoco deje un hueco.
                if z > capa.zoomMinimo { capa.pedir(z - 1, x >> 1, y >> 1, v) { [weak self] in self?.redibujar(aca) } }
                cubrir(z, x, y, v, g)
            }
        }
    }

    /// La justa; si no, las cuatro de más cerca; si no, el pedazo de la de más lejos.
    private func cubrir(_ z: Int, _ x: Int, _ y: Int, _ v: String, _ g: CGContext) {
        if dibujarSiEsta(z, x, y, v, g, abajo: 2) { return }
        var arriba = z - 1
        while arriba >= capa.zoomMinimo {
            let s = z - arriba
            if let t = capa.enMemoria(arriba, x >> s, y >> s, v) {
                guard let i = t.imagen else { return }
                g.saveGState()
                g.clip(to: rect(for: Self.lugar(z, x, y)))
                poner(i, Self.lugar(arriba, x >> s, y >> s), g)
                g.restoreGState()
                return
            }
            arriba -= 1
        }
        if let i = capa.vacio { poner(i, Self.lugar(z, x, y), g) }
    }

    /// Las cuatro o ninguna: con transparencias, una encima de otra se vería doble.
    private func dibujarSiEsta(_ z: Int, _ x: Int, _ y: Int, _ v: String, _ g: CGContext, abajo: Int) -> Bool {
        guard esta(z, x, y, v, abajo) else { return false }
        if let t = capa.enMemoria(z, x, y, v) {
            if let i = t.imagen { poner(i, Self.lugar(z, x, y), g) }
        } else {
            for k in 0..<4 { _ = dibujarSiEsta(z + 1, x * 2 + k % 2, y * 2 + k / 2, v, g, abajo: abajo - 1) }
        }
        return true
    }

    private func esta(_ z: Int, _ x: Int, _ y: Int, _ v: String, _ abajo: Int) -> Bool {
        if capa.enMemoria(z, x, y, v) != nil { return true }
        guard abajo > 0, z < capa.zoomNativo else { return false }
        return (0..<4).allSatisfy { esta(z + 1, x * 2 + $0 % 2, y * 2 + $0 / 2, v, abajo - 1) }
    }

    private func poner(_ i: CGImage, _ donde: MKMapRect, _ g: CGContext) {
        let r = rect(for: donde)
        g.saveGState()
        g.translateBy(x: r.minX, y: r.maxY)
        g.scaleBy(x: 1, y: -1)
        g.draw(i, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
        g.restoreGState()
    }

    /// Llegan de a muchas: se redibuja una vez por tanda, no una por tesela.
    private func redibujar(_ r: MKMapRect) {
        let primera = candado.withLock { let p = pendiente.isNull; pendiente = pendiente.union(r); return p }
        guard primera else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            let todo = candado.withLock { let t = self.pendiente; self.pendiente = .null; return t }
            setNeedsDisplay(todo)
        }
    }
}
