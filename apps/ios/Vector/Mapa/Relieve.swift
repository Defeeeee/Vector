import CoreGraphics
import Foundation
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
