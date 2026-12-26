import Foundation

/// Los espacios aéreos, las FIR, los corredores y los aeródromos para volar sin red (0.5).
///
/// La app trae una copia adentro (`Recursos/datos-vuelo.json`), así que anda desde la primera
/// vez y sin señal. Con red, una vez por día baja la de la web (`/api/app/datos-vuelo`, lo mismo
/// que dibuja el Mapa) y la guarda en Application Support.
@MainActor
final class DatosParaVolar: ObservableObject {
    static let shared = DatosParaVolar()

    @Published private(set) var datos: DatosVuelo?
    /// De cuándo es la copia que se usa (la del archivo guardado; nil = la que vino con la app).
    @Published private(set) var bajadoEn: Date?

    private static var archivo: URL { URL.applicationSupportDirectory.appending(path: "datos-vuelo.json") }
    private static let cada: TimeInterval = 24 * 3600

    /// Los puntos por su código, para ubicar una ruta sin red.
    private(set) var catalogo = Catalogo(nil)
    private var porCodigo: [String: DatosVuelo.Aerodromo] = [:]
    func aerodromo(_ codigo: String) -> DatosVuelo.Aerodromo? { porCodigo[codigo] }
    private func armar() {
        catalogo = Catalogo(datos)
        porCodigo = Dictionary((datos?.aerodromos ?? []).map { ($0.codigo, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private init() {
        // Lo guardado por una versión anterior de la app no trae los puntos de ruta o las pistas: ahí vale más
        // la copia que vino con ésta.
        if let d = try? Data(contentsOf: Self.archivo), let v = Self.leer(d), Self.completa(v) {
            datos = v
            bajadoEn = (try? FileManager.default.attributesOfItem(atPath: Self.archivo.path)[.modificationDate]) as? Date
        } else if let url = Bundle.main.url(forResource: "datos-vuelo", withExtension: "json"),
                  let d = try? Data(contentsOf: url) {
            datos = Self.leer(d)
        }
        armar()
    }

    private static func completa(_ v: DatosVuelo) -> Bool { v.fixes != nil && v.circuitoGeneral != nil && v.aerodromos.contains { !$0.pistas.isEmpty } }

    private static func leer(_ d: Data) -> DatosVuelo? {
        guard let v = try? JSONDecoder().decode(DatosVuelo.self, from: d), v.esquema == DatosVuelo.esquemaConocido else { return nil }
        return v
    }

    /// Baja la copia de la web si la guardada tiene más de un día. Sin red no pasa nada.
    func actualizarSiHaceFalta() async {
        if let b = bajadoEn, Date.now.timeIntervalSince(b) < Self.cada { return }
        var pedido = URLRequest(url: Config.web.appending(path: "api/app/datos-vuelo"))
        pedido.timeoutInterval = 30
        guard let (d, r) = try? await URLSession.shared.data(for: pedido),
              (r as? HTTPURLResponse)?.statusCode == 200, let v = Self.leer(d),
              Self.completa(v) || datos.map(Self.completa) != true else { return }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? d.write(to: Self.archivo, options: .atomic)
        datos = v
        armar()
        bajadoEn = .now
    }
}

/// Lo que `/api/puntos` contesta de un token de la ruta (`PuntoResuelto` de la web).
struct PuntoResuelto: Decodable {
    var codigo: String
    var clase: String
    var label: String
    var lat: Double
    var lon: Double
    var variacionW: Double?
    var tramo: [PuntoResuelto]?
}

private struct Resolucion: Decodable { var punto: PuntoResuelto? }

/// La ruta escrita, a puntos (como `tokensDeRuta` + `puntosDeRuta` de `lib/mapa-ruta.ts`).
enum RutaEscrita {
    static let maxTokens = 30

    /// "SADF DCT UGIMI W18 BCA" → ["SADF", "UGIMI", "W18", "BCA"].
    static func tokens(_ texto: String) -> [String] {
        Array(texto.uppercased()
            .components(separatedBy: CharacterSet(charactersIn: " ,-\n\t"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "DCT" }
            .prefix(maxTokens))
    }

    static func esAerovia(_ t: String) -> Bool {
        t.range(of: #"^U?[A-Z]\d{1,3}[A-Z]?$"#, options: .regularExpression) != nil
    }

    struct Resultado {
        var puntos: [PuntoRuta]
        var sinUbicar: [String]
        /// Del primer punto que la trae (un aeródromo del AIP), para los rumbos magnéticos.
        var variacionW: Double?
    }

    /// Cada token, con el catálogo del teléfono (la misma precedencia que `/api/puntos`); lo que no está
    /// (un aeródromo de afuera, un radial) se le pregunta a la web, si hay red.
    @MainActor
    static func paradas(_ texto: String, catalogo: Catalogo) async -> [RutaEditable.Parada] {
        let tk = tokens(texto)
        var out: [RutaEditable.Parada] = []
        for (i, t) in tk.enumerated() {
            let antes = i > 0 ? tk[i - 1] : "", despues = i + 1 < tk.count ? tk[i + 1] : ""
            if esAerovia(t) {
                if let tramo = catalogo.via(t, desde: antes, hasta: despues) {
                    out.append(.init(token: t, puntos: tramo, esVia: true))
                } else if let r = await preguntar(t, desde: antes, hasta: despues), r.clase == "aerovia" {
                    out.append(.init(token: t, puntos: (r.tramo ?? []).map { PuntoRuta(codigo: $0.codigo, nombre: $0.label, lat: $0.lat, lon: $0.lon) }, esVia: true))
                } else {
                    out.append(.init(token: t, puntos: [], sinUbicar: true))
                }
            } else if let p = catalogo.punto(t) {
                out.append(.init(token: t, puntos: [p]))
            } else if let r = await preguntar(t, desde: "", hasta: "") {
                out.append(.init(token: t, puntos: [PuntoRuta(codigo: r.codigo, nombre: r.label, lat: r.lat, lon: r.lon)]))
            } else {
                out.append(.init(token: t, puntos: [], sinUbicar: true))
            }
        }
        return out
    }

    /// Lo mismo, ya como puntos (para el grabador).
    @MainActor
    static func resolver(_ texto: String, datos: DatosVuelo?) async -> Resultado {
        let catalogo = DatosParaVolar.shared.catalogo
        let r = RutaEditable(paradas: await paradas(texto, catalogo: catalogo))
        return Resultado(puntos: r.puntos, sinUbicar: r.sinUbicar, variacionW: r.puntos.first.flatMap { catalogo.variacionW(cerca: $0.punto) })
    }

    private static func preguntar(_ q: String, desde: String, hasta: String) async -> PuntoResuelto? {
        var c = URLComponents(url: Config.web.appending(path: "api/puntos"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "q", value: q), .init(name: "desde", value: desde), .init(name: "hasta", value: hasta)]
        var pedido = URLRequest(url: c.url!)
        pedido.timeoutInterval = 8
        guard let (d, r) = try? await URLSession.shared.data(for: pedido), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONDecoder().decode(Resolucion.self, from: d))?.punto
    }
}
