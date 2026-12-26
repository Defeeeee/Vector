import CoreGraphics
import Foundation
import MapKit
import UIKit

/// La altura del terreno, de las teselas "terrarium" de los Terrain Tiles públicos de AWS (SRTM, GMTED y
/// otras fuentes abiertas). Cada píxel es una altura en metros. Lo leído queda en el teléfono.
///
/// Es para el perfil de la ruta: **orientativo**, con píxeles de unos 250 m. Sin red y sin guardar, nil:
/// "no sé" no es "no hay" (invariante 2).
actor Relieve {
    static let shared = Relieve()
    static let zoom = 9
    private var teselas: [String: [Int16]] = [:]
    private var orden: [String] = []

    /// Si el terreno de toda la ruta ya está en el teléfono, sin pedir nada.
    nonisolated static func guardado(_ puntos: [Punto], ladoNm: Double = 2) -> Bool {
        let n = pow(2, Double(zoom))
        var vistas = Set<String>()
        for (a, b) in zip(puntos, puntos.dropFirst()) {
            let largo = Nav.distanciaNm(a, b), rumbo = Nav.rumboVerdadero(a, b)
            for nm in stride(from: 0, through: largo + 1, by: 1) {
                let c = Nav.puntoDesde(a, rumbo, min(nm, largo))
                for q in [c, Nav.puntoDesde(c, rumbo + 90, ladoNm), Nav.puntoDesde(c, rumbo - 90, ladoNm)] {
                    let r = q.lat * .pi / 180
                    vistas.insert("\(Int((q.lon + 180) / 360 * n))-\(Int((1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * n))")
                }
            }
        }
        return vistas.allSatisfy { FileManager.default.fileExists(atPath: URL.cachesDirectory.appending(path: "relieve/\(zoom)/\($0).png").path) }
    }

    private func tesela(_ x: Int, _ y: Int) async -> [Int16]? {
        let clave = "\(x)-\(y)"
        if let t = teselas[clave] { return t }
        let archivo = URL.cachesDirectory.appending(path: "relieve/\(Self.zoom)/\(clave).png")
        var datos = try? Data(contentsOf: archivo)
        if datos == nil {
            var p = URLRequest(url: URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(Self.zoom)/\(x)/\(y).png")!)
            p.timeoutInterval = 12
            guard let (d, r) = try? await URLSession.shared.data(for: p), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            datos = d
            try? FileManager.default.createDirectory(at: archivo.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: archivo, options: .atomic)
        }
        guard let datos, let t = Self.leer(datos) else { return nil }
        teselas[clave] = t
        orden.append(clave)
        if orden.count > 60 { teselas[orden.removeFirst()] = nil }
        return t
    }

    /// Los bytes tal cual, sin pasar por un contexto: la conversión de color cambiaría las alturas.
    static func leer(_ d: Data) -> [Int16]? {
        guard let i = UIImage(data: d)?.cgImage, i.width == 256, i.height == 256, i.bitsPerComponent == 8,
              let datos = i.dataProvider?.data, let b = CFDataGetBytePtr(datos) else { return nil }
        let paso = i.bitsPerPixel / 8
        guard paso >= 3 else { return nil }
        let bgr = i.bitmapInfo.contains(.byteOrder32Little)
        var out = [Int16](repeating: 0, count: 256 * 256)
        for y in 0..<256 {
            for x in 0..<256 {
                let o = y * i.bytesPerRow + x * paso
                let r = Double(b[o + (bgr ? 2 : 0)]), g = Double(b[o + 1]), a = Double(b[o + (bgr ? 0 : 2)])
                out[y * 256 + x] = Int16(max(-500, min(9000, (r * 256 + g + a / 256 - 32768).rounded())))
            }
        }
        return out
    }

    func alturaFt(_ p: Punto) async -> Double? {
        let n = pow(2, Double(Self.zoom)) * 256
        let r = p.lat * .pi / 180
        let x = Int((p.lon + 180) / 360 * n), y = Int((1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * n)
        guard let t = await tesela(x / 256, y / 256) else { return nil }
        // El mar viene con su profundidad: para volar es cero.
        return Double(max(0, t[(y % 256) * 256 + x % 256])) * 3.28084
    }
}

extension Relieve {
    func alturas(_ p: [Punto]) async -> [Double?] {
        var out: [Double?] = []
        for x in p { out.append(await alturaFt(x)) }
        return out
    }
}

/// El corte de la ruta: terreno y espacios aéreos por distancia.
struct CorteDeRuta {
    struct Muestra { var nm: Double; var terrenoFt: Double? }
    struct Tramo: Identifiable { var id: String; var espacio: DatosVuelo.Espacio; var desdeNm: Double; var hastaNm: Double }
    var totalNm: Double
    var muestras: [Muestra]
    var espacios: [Tramo]
    var puntos: [(nombre: String, nm: Double)]

    var terrenoMaximo: Muestra? { muestras.filter { $0.terrenoFt != nil }.max { $0.terrenoFt! < $1.terrenoFt! } }
    /// Con una muestra sin dato, el máximo podría no ser el máximo.
    var terrenoCompleto: Bool { muestras.allSatisfy { $0.terrenoFt != nil } }

    /// `ladoNm`: el terreno es el más alto a esa distancia a cada lado de la ruta.
    static func armar(_ ruta: [PuntoRuta], espacios todos: [DatosVuelo.Espacio], ladoNm: Double = 2) async -> CorteDeRuta? {
        guard ruta.count > 1 else { return nil }
        let largos = zip(ruta, ruta.dropFirst()).map { Nav.distanciaNm($0.punto, $1.punto) }
        let total = largos.reduce(0, +)
        guard total > 0.5, total < 1500 else { return nil }
        let paso = max(0.4, total / 220)
        var muestras: [Muestra] = [], abiertos: [String: Double] = [:], tramos: [Tramo] = []
        var puntos = [(nombre: Planilla.nombreCorto(ruta[0]), nm: 0.0)]
        var base = 0.0, ultimo = 0.0
        for (i, largo) in largos.enumerated() {
            let a = ruta[i].punto, rumbo = Nav.rumboVerdadero(a, ruta[i + 1].punto)
            var d = i == 0 ? 0 : paso
            while d < largo + paso {
                if Task.isCancelled { return nil }
                let aca = min(d, largo), p = Nav.puntoDesde(a, rumbo, aca), nm = base + aca
                var alto: Double? = nil, falta = false
                for lado in stride(from: -ladoNm, through: ladoNm, by: 0.5) {
                    if let h = await Relieve.shared.alturaFt(lado == 0 ? p : Nav.puntoDesde(p, rumbo + 90, lado)) { alto = max(alto ?? 0, h) } else { falta = true }
                }
                muestras.append(Muestra(nm: nm, terrenoFt: falta ? nil : alto))
                for e in todos {
                    let dentro = EnVuelo.dentro(e, p)
                    if dentro, abiertos[e.id] == nil { abiertos[e.id] = nm }
                    if !dentro, let desde = abiertos.removeValue(forKey: e.id) {
                        tramos.append(Tramo(id: "\(e.id)-\(desde)", espacio: e, desdeNm: desde, hastaNm: ultimo))
                    }
                }
                ultimo = nm
                if d >= largo { break }
                d += paso
            }
            base += largo
            puntos.append((Planilla.nombreCorto(ruta[i + 1]), base))
        }
        for (id, desde) in abiertos { if let e = todos.first(where: { $0.id == id }) { tramos.append(Tramo(id: "\(id)-\(desde)", espacio: e, desdeNm: desde, hastaNm: total)) } }
        return CorteDeRuta(totalNm: total, muestras: muestras, espacios: tramos.sorted { $0.desdeNm < $1.desdeNm }, puntos: puntos)
    }
}

/// El terreno según tu altitud: rojo si está a tu altura o hasta 100 ft abajo, amarillo hasta 1.000 ft, nada
/// si está más abajo. Donde no se pudo leer la altura (o no se sabe la tuya) va **a rayas**: el mapa limpio
/// tiene que querer decir "está más abajo", nunca "no sé" (invariante 2).
final class CapaTerreno: CapaDeTeselas {
    private let candado = NSLock()
    private var altitud: Double?
    private let leidas = NSCache<NSString, Alturas>()
    private final class Alturas { let v: [Int16]; init(_ v: [Int16]) { self.v = v } }

    init(altitudFt: Double?) {
        altitud = altitudFt.map { ($0 / 200).rounded() * 200 }
        super.init(id: "terreno", zoomMinimo: 4, zoomNativo: 11)
        leidas.countLimit = 80
    }

    /// De a 200 ft, para no repintar con cada lectura. true si hay que repintar.
    func poner(_ ft: Double?) -> Bool {
        let nueva = ft.map { ($0 / 200).rounded() * 200 }
        return candado.withLock {
            // En el borde de dos escalones, el GPS lo haría parpadear.
            if let ft, let a = altitud, abs(ft - a) < 150 { return false }
            guard nueva != altitud else { return false }
            altitud = nueva
            return true
        }
    }

    override var variante: String { candado.withLock { altitud.map { String(Int($0)) } ?? "sin" } }
    override var vacio: CGImage? { Self.rayas }

    override func leer(_ z: Int, _ x: Int, _ y: Int, _ variante: String) async -> Leida {
        guard let ft = Double(variante) else { return Self.rayas.map { .imagen($0) } ?? .fallo }
        if let t = await alturas(z, x, y) { return Self.pintar(t, x, y, 0, ft).map { .imagen($0) } ?? .fallo }
        // Sin señal queda lo que se guardó con la ruta, que es de zoom 9.
        if z > Relieve.zoom {
            let s = z - Relieve.zoom
            if let t = await alturas(Relieve.zoom, x >> s, y >> s) { return Self.pintar(t, x, y, s, ft).map { .imagen($0) } ?? .fallo }
        }
        return .fallo
    }

    private func alturas(_ z: Int, _ x: Int, _ y: Int) async -> [Int16]? {
        let clave = "\(z)/\(x)-\(y)"
        if let t = leidas.object(forKey: clave as NSString) { return t.v }
        let archivo = URL.cachesDirectory.appending(path: "relieve/\(clave).png")
        var datos = try? Data(contentsOf: archivo)
        if datos == nil {
            var q = URLRequest(url: URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(z)/\(x)/\(y).png")!)
            q.timeoutInterval = 12
            guard let (d, r) = try? await URLSession.shared.data(for: q), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            datos = d
            try? FileManager.default.createDirectory(at: archivo.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: archivo, options: .atomic)
        }
        guard let datos, let t = Relieve.leer(datos) else { return nil }
        leidas.setObject(Alturas(t), forKey: clave as NSString)
        return t
    }

    private static func pintar(_ t: [Int16], _ px: Int, _ py: Int, _ sube: Int, _ ft: Double) -> CGImage? {
        let rojo = Int16(max(-500, min(9000, (ft - 100) / 3.28084))), amarillo = Int16(max(-500, min(9000, (ft - 1000) / 3.28084)))
        let mascara = (1 << sube) - 1, x0 = ((px & mascara) * 256) >> sube, y0 = ((py & mascara) * 256) >> sube
        return pintar { x, y in
            // El mar viene con su profundidad: para volar es cero.
            let h = max(0, t[(y0 + (y >> sube)) * 256 + x0 + (x >> sube)])
            return h >= rojo ? (225, 30, 40, 255) : h >= amarillo ? (245, 200, 30, 255) : (0, 0, 0, 0)
        }
    }

    private static let rayas = pintar { x, y in (x + y) % 24 < 3 ? (170, 170, 170, 255) : (0, 0, 0, 0) }
}
