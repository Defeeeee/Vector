import MapKit
import SwiftUI

/// Qué se ve en el mapa (0.11). Se combinan todas: cada carta y las nubes tienen su opacidad.
enum Capa: String, CaseIterable, Codable, Identifiable {
    case cartaInf = "inf", cartaSup = "sup", cartaVfr = "vfr"
    case nubes, metar, viento, terreno, trafico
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
        case .metar: "Categoría de vuelo"
        case .viento: "Viento"
        case .terreno: "Terreno"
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
        case .fixes: "Fijos de aerovía"
        case .anillos: "Anillos de distancia"
        case .vector: "Vector de derrota"
        }
    }

    /// Una imagen entera: lleva opacidad.
    var esImagen: Bool { [.cartaInf, .cartaSup, .cartaVfr, .nubes, .terreno].contains(self) }

    static let cartas: [Capa] = [.cartaVfr, .cartaInf, .cartaSup]

    /// Lo que se prende junto con un solo toque; el detalle se abre con la flecha.
    struct Grupo: Identifiable { var nombre: String; var capas: [Capa]; var id: String { nombre } }
    static let superpuestas: [Grupo] = [
        .init(nombre: "Categoría de vuelo", capas: [.metar]),
        .init(nombre: "Viento", capas: [.viento]),
        .init(nombre: "Nubes", capas: [.nubes]),
        .init(nombre: "Tráfico", capas: [.trafico]),
        .init(nombre: "Terreno", capas: [.terreno]),
        .init(nombre: "Espacios aéreos", capas: [.tma, .ctr, .atz, .firs]),
        .init(nombre: "VFR", capas: [.corredores, .sectores, .puntosVfr, .visuales]),
        .init(nombre: "Aeródromos", capas: [.aerodromos, .chicos]),
        .init(nombre: "Radioayudas", capas: [.radioayudas]),
        .init(nombre: "Fijos de aerovía", capas: [.fixes]),
        .init(nombre: "Vector de derrota", capas: [.vector]),
        .init(nombre: "Anillos", capas: [.anillos]),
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

    private struct Guardado: Codable { var visibles: [Capa]; var opacidad: [String: Double]; var fondo: String; var version: Int? }
    private static let clave = "vector.mapa.capas"
    static let deEntrada: Set<Capa> = [.metar, .viento, .trafico, .tma, .ctr, .atz, .corredores, .aerodromos, .chicos, .radioayudas, .puntosVfr, .visuales, .vector]

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.clave), let g = try? JSONDecoder().decode(Guardado.self, from: d) {
            // El viento es de la 0.12: a quien ya tenía capas guardadas se le prende una vez.
            visibles = Set(g.visibles).union(g.version == nil ? [.viento] : [])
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
        let g = Guardado(visibles: Array(visibles), opacidad: Dictionary(uniqueKeysWithValues: opacidad.map { ($0.rawValue, $1) }), fondo: fondo.rawValue, version: 2)
        if let d = try? JSONEncoder().encode(g) { UserDefaults.standard.set(d, forKey: Self.clave) }
    }

    /// Un grupo a medias se completa; entero, se apaga.
    func alternar(_ g: [Capa]) {
        let base = g.filter { $0 != .firs }
        if base.allSatisfy(visibles.contains) { visibles.subtract(g) } else { visibles.formUnion(base) }
    }
    func alternar(_ c: Capa) { if visibles.contains(c) { visibles.remove(c) } else { visibles.insert(c) } }
    func opacidadDe(_ c: Capa) -> Double { opacidad[c] ?? (c == .nubes ? 0.6 : c == .terreno ? 0.55 : 0.9) }
    var opacidades: [Capa: Double] { Dictionary(uniqueKeysWithValues: Capa.allCases.filter(\.esImagen).map { ($0, opacidadDe($0)) }) }
    func ligadura(_ c: Capa) -> Binding<Double> {
        Binding(get: { self.opacidadDe(c) }, set: { self.opacidad[c] = $0 })
    }
}

/// El menú de capas: a la izquierda, sobre qué se vuela (el fondo y las cartas); a la derecha, lo que se
/// superpone. Un toque prende o apaga; lo prendido lleva el fondo cian.
struct MenuDeCapas: View {
    let altoMaximo: CGFloat
    @ObservedObject private var capas = CapasMapa.shared
    @ObservedObject private var tiempo = TiempoEnElMapa.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @State private var abierto: String?

    var body: some View {
        AltoJusto(maximo: altoMaximo) {
            VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    titulo("Mapa")
                    ForEach(FondoMapa.allCases) { f in
                        fila(f.nombre, prendida: capas.fondo == f, marca: capas.fondo == f ? "largecircle.fill.circle" : "circle") { capas.fondo = f }
                    }
                    titulo("Cartas del AIP").padding(.top, 14)
                    ForEach(Capa.cartas) { c in capa(c) }
                }
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 0.5)
                VStack(alignment: .leading, spacing: 0) {
                    titulo("Superponer")
                    ForEach(Capa.superpuestas) { g in
                        if g.capas.count == 1 { capa(g.capas[0]) } else { grupo(g) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if capas.visibles.contains(.metar) { leyenda }
                if capas.visibles.contains(.terreno) {
                    Text("Terreno: en rojo, a tu altitud o hasta 100 ft por debajo; en amarillo, hasta 1.000 ft. A rayas, sin dato. En tierra usa la altitud de la ruta. Orientativo y sin obstáculos.")
                }
                Text("Cartas: AIRAC \(datos.datos?.cartas?.airac ?? "—"). METAR de aviationweather.gov\(tiempo.leidoEn.map { ", \(Formato.hace($0))" } ?? ""): su categoría no son los mínimos de la RAAC 91. Nubes: NASA GIBS. El tráfico es ayuda, no anticolisión.")
                if capas.visibles.contains(.visuales) { Text("Visuales de Morón: indicativo, vale la carta. Vías: © colaboradores de OpenStreetMap.") }
                Text("Para medir, dejá dos dedos apoyados en el mapa.")
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 8)
        }
    }

    private var leyenda: some View {
        HStack(spacing: 14) {
            ForEach([("VFR", UIColor.systemGreen), ("MVFR", .systemBlue), ("IFR", .systemRed), ("LIFR", .systemPurple)], id: \.0) { t, c in
                HStack(spacing: 5) { Circle().fill(Color(c)).frame(width: 9, height: 9); Text(t).font(Tema.mono(11, .semibold)).foregroundStyle(.white) }
            }
        }
    }

    private func titulo(_ t: String) -> some View {
        Rotulo(t).padding(.horizontal, 14).frame(height: 30)
    }

    private func fila(_ t: String, prendida: Bool, marca: String? = nil, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            HStack(spacing: 10) {
                Image(systemName: marca ?? (prendida ? "checkmark" : "circle")).font(.system(size: 13, weight: .bold))
                    .foregroundStyle(prendida ? Tema.cian : .clear.opacity(0)).frame(width: 16)
                Text(t).font(.subheadline.weight(prendida ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(prendida ? .white : Color.white.opacity(0.75))
                Spacer(minLength: 0)
            }
            .padding(.leading, 14).padding(.trailing, 6)
            .frame(height: 44)
            .background(prendida ? Tema.cian.opacity(0.20) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(prendida ? .isSelected : [])
    }

    @ViewBuilder
    private func capa(_ c: Capa) -> some View {
        let si = capas.visibles.contains(c)
        fila(c.nombre, prendida: si) { capas.alternar(c) }
        if si, c.esImagen {
            Slider(value: capas.ligadura(c), in: 0.15...1).tint(Tema.cian).controlSize(.mini)
                .padding(.horizontal, 14).frame(height: 34).background(Tema.cian.opacity(0.08))
                .accessibilityLabel("Opacidad de \(c.nombre)")
        }
    }

    @ViewBuilder
    private func grupo(_ g: Capa.Grupo) -> some View {
        let n = g.capas.filter(capas.visibles.contains).count
        fila(g.nombre, prendida: n > 0) { capas.alternar(g.capas) }
            .overlay(alignment: .trailing) {
                Button { withAnimation(.snappy) { abierto = abierto == g.id ? nil : g.id } } label: {
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(abierto == g.id ? 180 : 0)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Elegir dentro de \(g.nombre)")
            }
        if abierto == g.id {
            ForEach(g.capas) { c in
                Toggle(c.nombre, isOn: Binding(get: { capas.visibles.contains(c) }, set: { _ in capas.alternar(c) }))
                    .font(.footnote).tint(Tema.cian).controlSize(.mini).lineLimit(1)
                    .padding(.leading, 40).padding(.trailing, 14).frame(height: 40)
            }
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
        var wdir: TextoONumero?
        var wspd: TextoONumero?
        var wgst: TextoONumero?
        var visib: TextoONumero?
        var temp: Double?
        var dewp: Double?
        var altim: Double?
        var cover: String?
        var clouds: [Nube]?
        struct Nube: Codable, Equatable { var cover: String?; var base: Double? }
        struct Viento: Equatable { var de: Double?; var kt: Double; var rafaga: Double? }

        /// `de` es nil si es variable.
        var viento: Viento? { wspd?.numero.map { Viento(de: wdir?.numero, kt: $0, rafaga: wgst?.numero) } }
        /// "240° 6 kt", "Variable 3 kt", "Calma".
        var vientoTexto: String? {
            viento.map { v in v.kt < 1 ? "Calma" : (v.de.map { String(format: "%03d° ", Int($0)) } ?? "Var. ") + "\(Int(v.kt))" + (v.rafaga.map { "–\(Int($0))" } ?? "") + " kt" }
        }
        /// Viene en millas terrestres; "6+" es más de seis.
        var visibilidadTexto: String? {
            guard let v = visib else { return nil }
            if v.texto.hasSuffix("+") { return "+10 km" }
            return v.numero.map { m in let km = m * 1.609; return km >= 9.6 ? "+10 km" : km >= 5 ? "\(Int(km.rounded())) km" : "\(Formato.entero(Int((km * 10).rounded()) * 100)) m" }
        }
        /// La capa BKN u OVC más baja. Sin capas informadas, no se dice que no hay.
        var techoTexto: String? {
            if cover == "CAVOK" { return "CAVOK" }
            let t = (clouds ?? []).filter { ["BKN", "OVC", "OVX"].contains($0.cover ?? "") }
            if !t.isEmpty { return t.compactMap(\.base).min().map { "\(Formato.entero(Int($0))) ft" } }
            return (clouds ?? []).isEmpty && !["CLR", "SKC", "NSC"].contains(cover ?? "") ? nil : "Sin techo"
        }
        var id: String { icaoId }
        var hora: Date { Date(timeIntervalSince1970: obsTime) }
        /// Pasada una hora y media ya no se pinta con su color: no se sabe cómo está ahora.
        var vigente: Bool { Date.now.timeIntervalSince(hora) < 90 * 60 }
    }

    /// aviationweather.gov manda 240 o "VRB", 6 o "6+".
    struct TextoONumero: Codable, Equatable {
        var texto: String
        var numero: Double? { Double(texto) }
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let n = try? c.decode(Double.self) { texto = String(n) } else { texto = try c.decode(String.self) }
        }
        func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(texto) }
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
/// La imagen llega hasta el zoom 6 (unos 2 km por píxel); de ahí en más se estira. El gris de la tierra sin nubes se vuelve transparente: queda sólo la nube.
final class CapaNubes: CapaDeTeselas {
    /// La imagen cambia cada 10 minutos; esto evita que quede la primera del día.
    private let tanda = Int(Date.now.timeIntervalSince1970 / 600)

    init() { super.init(id: "nubes-\(tanda)", zoomMinimo: 2, zoomNativo: 6) }

    override func leer(_ z: Int, _ x: Int, _ y: Int, _ variante: String) async -> Leida {
        let url = URL(string: "https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/GOES-East_ABI_Band13_Clean_Infrared/default/default/GoogleMapsCompatible_Level6/\(z)/\(y)/\(x).png?t=\(tanda)")!
        guard let (d, r) = try? await URLSession.shared.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200, let i = Self.soloNubes(d) else { return .fallo }
        return .imagen(i)
    }

    /// Gris oscuro (tierra y mar calientes) → transparente; gris claro → blanco; los colores de los topes
    /// muy fríos (tormenta) quedan.
    private static func soloNubes(_ d: Data) -> CGImage? {
        guard let i = decodificar(d) else { return nil }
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
        return c.makeImage()
    }
}
