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

    private init() {
        if let d = try? Data(contentsOf: Self.archivo), let v = Self.leer(d) {
            datos = v
            bajadoEn = (try? FileManager.default.attributesOfItem(atPath: Self.archivo.path)[.modificationDate]) as? Date
        } else if let url = Bundle.main.url(forResource: "datos-vuelo", withExtension: "json"),
                  let d = try? Data(contentsOf: url) {
            datos = Self.leer(d)
        }
    }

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
              (r as? HTTPURLResponse)?.statusCode == 200, let v = Self.leer(d) else { return }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? d.write(to: Self.archivo, options: .atomic)
        datos = v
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

    /// Con red, cada token se resuelve contra `/api/puntos` (aerovías, fixes, radioayudas,
    /// coordenadas). Sin red, sólo los aeródromos, con el paquete del teléfono.
    static func resolver(_ texto: String, datos: DatosVuelo?) async -> Resultado {
        let tk = tokens(texto)
        var puntos: [PuntoRuta] = []
        var sinUbicar: [String] = []
        var variacion: Double?
        func agregar(_ p: PuntoRuta) {
            if let u = puntos.last, u.codigo == p.codigo, abs(u.lat - p.lat) < 1e-6 { return }
            puntos.append(p)
        }
        for (i, t) in tk.enumerated() {
            let aerovia = esAerovia(t)
            if let r = await preguntar(t, desde: aerovia && i > 0 ? tk[i - 1] : "", hasta: aerovia && i + 1 < tk.count ? tk[i + 1] : "") {
                if variacion == nil { variacion = r.variacionW }
                if r.clase == "aerovia" {
                    for p in r.tramo ?? [] { agregar(PuntoRuta(codigo: p.codigo, nombre: p.label, lat: p.lat, lon: p.lon)) }
                } else {
                    agregar(PuntoRuta(codigo: r.codigo, nombre: r.label, lat: r.lat, lon: r.lon))
                }
            } else if let a = datos?.aerodromos.first(where: { $0.icao == t || $0.local == t }) {
                agregar(PuntoRuta(codigo: t, nombre: a.nombre, lat: a.lat, lon: a.lon))
            } else {
                sinUbicar.append(t)
            }
        }
        return Resultado(puntos: puntos, sinUbicar: sinUbicar, variacionW: variacion)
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
