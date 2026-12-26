import MapKit
import SwiftUI

/// Qué se ve en el mapa (0.11). Se combinan todas: cada carta y las nubes tienen su opacidad.
enum Capa: String, CaseIterable, Codable, Identifiable {
    case cartaInf = "inf", cartaSup = "sup", cartaVfr = "vfr"
    case nubes, metar, trafico
    case tma, ctr, atz, firs
    case corredores, sectores, visuales
    case aerodromos, chicos, radioayudas, puntosVfr, fixes
    case anillos, vector

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .cartaInf: "En ruta inferior"
        case .cartaSup: "En ruta superior"
        case .cartaVfr: "VFR Baires y Córdoba"
        case .nubes: "Nubes (satélite)"
        case .metar: "METAR"
        case .trafico: "Tráfico"
        case .tma: "TMA"
        case .ctr: "CTR"
        case .atz: "ATZ"
        case .firs: "FIR"
        case .corredores: "Corredores VFR"
        case .sectores: "Sectores VFR"
        case .visuales: "Visuales de Morón"
        case .aerodromos: "Aeródromos"
        case .chicos: "Pistas chicas"
        case .radioayudas: "Radioayudas"
        case .puntosVfr: "Puntos VFR"
        case .fixes: "Puntos de aerovía"
        case .anillos: "Anillos de distancia"
        case .vector: "Dónde vas a estar"
        }
    }

    var detalle: String {
        switch self {
        case .cartaInf: "ENR 6 · INF 1, 2 y 3"
        case .cartaSup: "ENR 6 · SUP 1, 2 y 3"
        case .cartaVfr: "ENR 6.10 y 6.9"
        case .nubes: "GOES infrarrojo, cada 10 min"
        case .metar: "Categoría de cada estación"
        case .trafico: "ADS-B a 20 NM"
        case .tma: "Áreas de control terminal"
        case .ctr: "Zonas de control"
        case .atz: "Tránsito de aeródromo"
        case .firs: "Límites de cada centro"
        case .corredores: "Con su ancho (ENR 3.3)"
        case .sectores: "Clase G, con su techo"
        case .visuales: "Llegadas y salidas, indicativo"
        case .aerodromos: "Controlados y principales"
        case .chicos: "Todas las demás"
        case .radioayudas: "VOR, NDB y DME"
        case .puntosVfr: "Los de los corredores"
        case .fixes: "De cinco letras"
        case .anillos: "5, 10 y 20 NM"
        case .vector: "En 2, 5 y 10 minutos"
        }
    }

    var icono: String {
        switch self {
        case .cartaInf, .cartaSup, .cartaVfr: "map"
        case .nubes: "cloud"
        case .metar: "wind"
        case .trafico: "airplane"
        case .tma, .ctr, .atz: "square.dashed"
        case .firs: "rectangle.split.2x1"
        case .corredores: "road.lanes"
        case .sectores: "hexagon"
        case .visuales: "arrow.turn.up.right"
        case .aerodromos: "circle.circle"
        case .chicos: "circle"
        case .radioayudas: "dot.radiowaves.left.and.right"
        case .puntosVfr: "mappin"
        case .fixes: "triangle"
        case .anillos: "target"
        case .vector: "arrow.up"
        }
    }

    /// Una imagen entera: lleva opacidad.
    var esImagen: Bool { [.cartaInf, .cartaSup, .cartaVfr, .nubes].contains(self) }

    static let grupos: [(titulo: String, capas: [Capa])] = [
        ("Cartas del AIP", [.cartaVfr, .cartaInf, .cartaSup]),
        ("Tiempo y tráfico", [.metar, .nubes, .trafico]),
        ("Espacios aéreos", [.tma, .ctr, .atz, .firs, .corredores, .sectores]),
        ("Puntos", [.aerodromos, .chicos, .radioayudas, .puntosVfr, .fixes, .visuales]),
        ("Tu avión", [.vector, .anillos]),
    ]
}

enum FondoMapa: String, CaseIterable, Identifiable {
    case oscuro, claro, satelite
    var id: String { rawValue }
    var nombre: String { switch self { case .oscuro: "Oscuro"; case .claro: "Claro"; case .satelite: "Satélite" } }
}

/// Lo elegido, guardado en el teléfono.
@MainActor
final class CapasMapa: ObservableObject {
    static let shared = CapasMapa()

    @Published var visibles: Set<Capa> { didSet { guardar() } }
    @Published var opacidad: [Capa: Double] { didSet { guardar() } }
    @Published var fondo: FondoMapa { didSet { guardar() } }

    private struct Guardado: Codable { var visibles: [Capa]; var opacidad: [String: Double]; var fondo: String }
    private static let clave = "vector.mapa.capas"
    static let deEntrada: Set<Capa> = [.metar, .trafico, .tma, .ctr, .atz, .corredores, .aerodromos, .chicos, .radioayudas, .puntosVfr, .visuales, .vector]

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.clave), let g = try? JSONDecoder().decode(Guardado.self, from: d) {
            visibles = Set(g.visibles)
            opacidad = Dictionary(uniqueKeysWithValues: g.opacidad.compactMap { k, v in Capa(rawValue: k).map { ($0, v) } })
            fondo = FondoMapa(rawValue: g.fondo) ?? .oscuro
        } else {
            visibles = Self.deEntrada
            opacidad = [:]
            fondo = .oscuro
        }
        #if DEBUG
        // Para las capturas: VECTOR_MAPA_CAPAS="vfr,nubes" suma capas.
        if let c = Config.desarrollo("VECTOR_MAPA_CAPAS") { visibles.formUnion(c.split { $0 == "," || $0 == " " }.compactMap { Capa(rawValue: String($0)) }) }
        #endif
    }

    private func guardar() {
        let g = Guardado(visibles: Array(visibles), opacidad: Dictionary(uniqueKeysWithValues: opacidad.map { ($0.rawValue, $1) }), fondo: fondo.rawValue)
        if let d = try? JSONEncoder().encode(g) { UserDefaults.standard.set(d, forKey: Self.clave) }
    }

    func alternar(_ c: Capa) { if visibles.contains(c) { visibles.remove(c) } else { visibles.insert(c) } }
    func opacidadDe(_ c: Capa) -> Double { opacidad[c] ?? (c == .nubes ? 0.6 : 0.9) }
    var opacidades: [Capa: Double] { Dictionary(uniqueKeysWithValues: Capa.allCases.filter(\.esImagen).map { ($0, opacidadDe($0)) }) }
    func ligadura(_ c: Capa) -> Binding<Double> {
        Binding(get: { self.opacidadDe(c) }, set: { self.opacidad[c] = $0 })
    }
}

/// El menú de capas: el fondo y las capas por grupo, con la opacidad de cada imagen prendida.
struct MenuDeCapas: View {
    @ObservedObject private var capas = CapasMapa.shared
    @ObservedObject private var tiempo = TiempoEnElMapa.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Picker("Fondo", selection: $capas.fondo) {
                        ForEach(FondoMapa.allCases) { Text($0.nombre).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    ForEach(Capa.grupos, id: \.titulo) { g in
                        VStack(alignment: .leading, spacing: 12) {
                            Rotulo(g.titulo)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 10)], alignment: .leading, spacing: 10) {
                                ForEach(g.capas) { boton($0) }
                            }
                            ForEach(g.capas.filter { $0.esImagen && capas.visibles.contains($0) }) { c in
                                HStack(spacing: 12) {
                                    Text(c.nombre).font(.footnote).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                                    Slider(value: capas.ligadura(c), in: 0.15...1).tint(Tema.cian)
                                        .accessibilityLabel("Opacidad de \(c.nombre)")
                                }
                            }
                            if let n = nota(g.titulo) {
                                Text(n).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Tema.noche)
            .navigationTitle("Capas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } }
        }
    }

    private func boton(_ c: Capa) -> some View {
        let prendida = capas.visibles.contains(c)
        return Button { capas.alternar(c) } label: {
            HStack(spacing: 10) {
                Image(systemName: c.icono).font(.system(size: 15, weight: .semibold)).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.nombre).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(c.detalle).font(.caption2).foregroundStyle(prendida ? Tema.noche.opacity(0.7) : .secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(prendida ? Tema.noche : .primary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(prendida ? Tema.cian : Tema.tarjetaAlta, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(prendida ? .isSelected : [])
    }

    private func nota(_ grupo: String) -> String? {
        switch grupo {
        case "Cartas del AIP": return "La carta tal cual, ciclo AIRAC \(datos.datos?.cartas?.airac ?? "—"). Se ven sin señal las que guardaste."
        case "Tiempo y tráfico":
            let de = tiempo.leidoEn.map { " Leído \(Formato.hace($0))." } ?? ""
            return "La categoría del METAR es la de aviationweather.gov, no los mínimos de la RAAC 91.\(de) Nubes: NASA GIBS. El tráfico es ayuda, no anticolisión."
        case "Puntos": return capas.visibles.contains(.visuales) ? "Los visuales de Morón salen de la carta del AIP: indicativo, vale la carta. Vías: © colaboradores de OpenStreetMap." : nil
        default: return nil
        }
    }
}

// MARK: - El tiempo

/// Los METAR de Argentina y los vecinos en un solo pedido a aviationweather.gov, cada 5 minutos con el
/// mapa a la vista. Queda el último en el teléfono, con su hora. **Se piden por código**: por zona
/// (`bbox`) ese servicio ralea y deja afuera a Aeroparque y San Fernando.
@MainActor
final class TiempoEnElMapa: ObservableObject {
    static let shared = TiempoEnElMapa()

    struct Estacion: Codable, Identifiable, Equatable {
        var icaoId: String
        var name: String?
        var lat: Double
        var lon: Double
        var obsTime: Double
        var rawOb: String
        var fltCat: String?
        var id: String { icaoId }
        var hora: Date { Date(timeIntervalSince1970: obsTime) }
        /// Pasada una hora y media ya no se pinta con su color: no se sabe cómo está ahora.
        var vigente: Bool { Date.now.timeIntervalSince(hora) < 90 * 60 }
    }

    /// Un registro ilegible no se lleva a los demás.
    private struct Una: Decodable { var e: Estacion?; init(from d: Decoder) throws { e = try? Estacion(from: d) } }

    @Published private(set) var estaciones: [Estacion] = []
    @Published private(set) var leidoEn: Date?
    private var intento: Date?
    private static let vecinos = ["SUMU", "SUAA", "SULS", "SUCA", "SUSO", "SGAS", "SBFI", "SBPA", "SCEL", "SCTE", "SCCI"]
    private static var archivo: URL { URL.cachesDirectory.appending(path: "metar-mapa.json") }

    private init() {
        if let d = try? Data(contentsOf: Self.archivo), let e = try? JSONDecoder().decode([Estacion].self, from: d) {
            estaciones = e
            leidoEn = (try? FileManager.default.attributesOfItem(atPath: Self.archivo.path)[.modificationDate]) as? Date
        }
    }

    func actualizar() async {
        if let i = intento, Date.now.timeIntervalSince(i) < 60 { return }
        if let l = leidoEn, Date.now.timeIntervalSince(l) < 300 { return }
        let codigos = (DatosParaVolar.shared.datos?.aerodromos ?? []).map(\.icao).filter { $0.count == 4 && $0.hasPrefix("SA") }
        guard !codigos.isEmpty else { return }
        intento = .now
        var pedido = URLRequest(url: URL(string: "https://aviationweather.gov/api/data/metar?format=json&ids=\((codigos + Self.vecinos).joined(separator: ","))")!)
        pedido.timeoutInterval = 15
        guard let (d, r) = try? await URLSession.shared.data(for: pedido), (r as? HTTPURLResponse)?.statusCode == 200,
              let lista = try? JSONDecoder().decode([Una].self, from: d) else { return }
        let nuevas = lista.compactMap(\.e)
        guard !nuevas.isEmpty else { return }
        estaciones = nuevas
        leidoEn = .now
        if let j = try? JSONEncoder().encode(nuevas) { try? j.write(to: Self.archivo, options: .atomic) }
    }

    /// La estación a menos de 3 NM (la del aeródromo) o la más cercana.
    func cerca(_ p: Punto, nm: Double) -> (Estacion, Double)? {
        estaciones.map { ($0, Nav.distanciaNm(p, Punto(lat: $0.lat, lon: $0.lon))) }.filter { $0.1 <= nm }.min { $0.1 < $1.1 }
    }

    static func color(_ e: Estacion) -> UIColor {
        guard e.vigente else { return .systemGray }
        switch e.fltCat {
        case "VFR": return .systemGreen
        case "MVFR": return .systemBlue
        case "IFR": return .systemRed
        case "LIFR": return .systemPurple
        default: return .systemGray
        }
    }
}

/// Las nubes del GOES Este en infrarrojo (NASA GIBS, dominio público). `default` es la última imagen.
///
/// La imagen llega hasta el zoom 6 (unos 2 km por píxel) y MapKit no la estira: de ahí en más se recorta la
/// tesela de arriba. Y el gris de la tierra sin nubes se vuelve transparente: queda sólo la nube.
final class CapaNubes: MKTileOverlay {
    /// La imagen cambia cada 10 minutos; esto evita que quede la primera del día.
    private let tanda = Int(Date.now.timeIntervalSince1970 / 600)
    private static let ultimo = 6
    private let listas = NSCache<NSString, UIImage>()

    init() {
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        minimumZ = 2
        maximumZ = 13
        tileSize = CGSize(width: 256, height: 256)
    }

    override func loadTile(at p: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let sube = max(0, p.z - Self.ultimo), z = p.z - sube, x = p.x >> sube, y = p.y >> sube
        let clave = "\(z)/\(y)/\(x)" as NSString
        let listo = { (i: UIImage) in
            guard sube > 0 else { return result(i.pngData(), nil) }
            // Sólo los píxeles de esta parte, con dos de margen para que empalme con la de al lado.
            let mascara = (1 << sube) - 1, px = 256 / CGFloat(1 << sube), escala = CGFloat(1 << sube)
            let x0 = CGFloat(p.x & mascara) * px, y0 = CGFloat(p.y & mascara) * px
            let corte = CGRect(x: x0 - 2, y: y0 - 2, width: px + 4, height: px + 4).integral.intersection(CGRect(x: 0, y: 0, width: 256, height: 256))
            guard let c = i.cgImage?.cropping(to: corte) else { return result(nil, URLError(.cannotDecodeContentData)) }
            let formato = UIGraphicsImageRendererFormat()
            formato.scale = 1
            let d = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: formato).pngData { g in
                g.cgContext.interpolationQuality = .medium
                UIImage(cgImage: c).draw(in: CGRect(x: (corte.minX - x0) * escala, y: (corte.minY - y0) * escala, width: corte.width * escala, height: corte.height * escala))
            }
            result(d, nil)
        }
        if let i = listas.object(forKey: clave) { return listo(i) }
        let url = URL(string: "https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/GOES-East_ABI_Band13_Clean_Infrared/default/default/GoogleMapsCompatible_Level6/\(clave).png?t=\(tanda)")!
        URLSession.shared.dataTask(with: url) { [listas] d, r, e in
            guard (r as? HTTPURLResponse)?.statusCode == 200, let d, let i = Self.soloNubes(d) else { return result(nil, e ?? URLError(.badServerResponse)) }
            listas.setObject(i, forKey: clave)
            listo(i)
        }.resume()
    }

    /// Gris oscuro (tierra y mar calientes) → transparente; gris claro → blanco; los colores de los topes
    /// muy fríos (tormenta) quedan.
    private static func soloNubes(_ d: Data) -> UIImage? {
        guard let i = UIImage(data: d)?.cgImage else { return nil }
        let w = i.width, h = i.height
        // La memoria es del contexto: con un arreglo propio, la imagen quedaba apuntando a memoria ya liberada.
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let m = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for k in stride(from: 0, to: w * h * 4, by: 4) {
            let r = Double(m[k]), g = Double(m[k + 1]), a = Double(m[k + 2])
            let alto = max(r, g, a), color = alto - min(r, g, a) > 40
            let alfa = color ? 1 : max(0, min(1, (alto - 110) / 110))
            for j in 0..<3 { m[k + j] = UInt8((color ? Double(m[k + j]) : 255) * alfa) }
            m[k + 3] = UInt8(255 * alfa)
        }
        return c.makeImage().map { UIImage(cgImage: $0) }
    }
}
