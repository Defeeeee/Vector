import Foundation

/*
 Los puntos de una ruta en el teléfono (0.11): aeródromos, radioayudas, puntos significativos,
 puntos VFR de los corredores y aerovías, del paquete `/api/app/datos-vuelo`. Con esto la ruta se
 ubica y se edita sin red. La precedencia es la de la web (`MapaClient` y `resolverCodigo` de
 `lib/resolucion-puntos.ts`): punto VFR, aeródromo, radioayuda, fix. Los casos los escribe
 `apps/web/src/lib/datos-vuelo.test.ts`.
 */

extension DatosVuelo {
    /// `[ident, tipo, nombre, lat, lon, frecuencia]`.
    struct Radioayuda: Codable, Equatable {
        var ident: String, tipo: String, nombre: String, lat: Double, lon: Double, frecuencia: String?
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            ident = try c.decode(String.self); tipo = try c.decode(String.self); nombre = try c.decode(String.self)
            lat = try c.decode(Double.self); lon = try c.decode(Double.self)
            frecuencia = try c.decodeIfPresent(String.self)
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(ident); try c.encode(tipo); try c.encode(nombre); try c.encode(lat); try c.encode(lon); try c.encode(frecuencia)
        }
    }

    /// `[designador, lat, lon]`.
    struct Fix: Codable, Equatable {
        var ident: String, lat: Double, lon: Double
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            ident = try c.decode(String.self); lat = try c.decode(Double.self); lon = try c.decode(Double.self)
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(ident); try c.encode(lat); try c.encode(lon)
        }
    }

    /// `[código, nombre, lat, lon]`: "BENAVIDEZ", "ESTACIÓN BENAVIDEZ".
    struct PuntoVfr: Codable, Equatable {
        var codigo: String, nombre: String, lat: Double, lon: Double
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            codigo = try c.decode(String.self); nombre = try c.decode(String.self)
            lat = try c.decode(Double.self); lon = try c.decode(Double.self)
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(codigo); try c.encode(nombre); try c.encode(lat); try c.encode(lon)
        }
    }

    /// `[designador, [puntos]]`.
    struct Aerovia: Codable, Equatable {
        var designador: String, puntos: [String]
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            designador = try c.decode(String.self); puntos = try c.decode([String].self)
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(designador); try c.encode(puntos)
        }
    }

    /// Los procedimientos visuales de Morón, calcados de la carta: indicativos, vale la carta.
    struct Visuales: Codable {
        struct Procedimiento: Codable, Identifiable { var id: String; var pista: String; var tipo: String; var titulo: String; var texto: String; var puntos: [[Double]] }
        struct Referencia: Codable { var nombre: String; var detalle: String; var tipo: String; var lat: Double; var lon: Double }
        struct Via: Codable { var nombre: String; var tramos: [[[Double]]] }
        var fuente: String
        var precision: String
        var procedimientos: [Procedimiento]
        var referencias: [Referencia]
        var vias: [Via]
        var fuenteVias: String
    }
}

/// Algo del mapa que se puede tocar y sumar a la ruta.
struct Lugar: Equatable, Identifiable {
    enum Clase: Int { case aerodromo, vfr, radioayuda, fix, coordenada }
    var clase: Clase
    var codigo: String
    var nombre: String
    var lat: Double
    var lon: Double
    /// La frecuencia de la radioayuda, o la torre o el canal del aeródromo.
    var frecuencia: String?
    var controlado: Bool?
    var tamano: String = "S"
    var pistas: [DatosVuelo.Aerodromo.Pista] = []
    var id: String { "\(clase.rawValue)-\(codigo)-\(lat)-\(lon)" }
    var punto: Punto { Punto(lat: lat, lon: lon) }
}

final class Catalogo {
    private(set) var lugares: [Lugar] = []
    private var porCodigo: [String: PuntoRuta] = [:]
    private var vias: [String: [String]] = [:]
    private var variaciones: [(Punto, Double)] = []

    init(_ datos: DatosVuelo?) {
        guard let datos else { return }
        var out: [Lugar] = []
        func anotar(_ codigo: String, _ nombre: String, _ lat: Double, _ lon: Double) {
            guard !codigo.isEmpty, porCodigo[codigo] == nil else { return }
            porCodigo[codigo] = PuntoRuta(codigo: codigo, nombre: nombre, lat: lat, lon: lon)
        }
        for p in datos.puntosVfr ?? [] {
            anotar(p.codigo, p.nombre.capitalized(with: Locale(identifier: "es_AR")), p.lat, p.lon)
            out.append(Lugar(clase: .vfr, codigo: p.codigo, nombre: p.nombre.capitalized(with: Locale(identifier: "es_AR")), lat: p.lat, lon: p.lon))
        }
        for a in datos.aerodromos where !a.codigo.isEmpty {
            anotar(a.icao, a.nombre, a.lat, a.lon)
            anotar(a.local, a.nombre, a.lat, a.lon)
            if let v = a.variacionW { variaciones.append((Punto(lat: a.lat, lon: a.lon), v)) }
            let radio = a.torre.map { "\($0.distintivo) \($0.mhz.joined(separator: " · "))" } ?? (a.canal.isEmpty ? nil : "Canal \(a.canal.joined(separator: " · "))")
            out.append(Lugar(clase: .aerodromo, codigo: a.codigo, nombre: a.nombre, lat: a.lat, lon: a.lon,
                             frecuencia: radio, controlado: a.controlado, tamano: a.tamano, pistas: a.pistas))
        }
        for r in datos.radioayudas ?? [] {
            anotar(r.ident, r.nombre, r.lat, r.lon)
            out.append(Lugar(clase: .radioayuda, codigo: r.ident, nombre: "\(r.tipo) \(r.nombre)", lat: r.lat, lon: r.lon, frecuencia: r.frecuencia))
        }
        for f in datos.fixes ?? [] {
            anotar(f.ident, "Punto significativo", f.lat, f.lon)
            out.append(Lugar(clase: .fix, codigo: f.ident, nombre: "Punto significativo", lat: f.lat, lon: f.lon))
        }
        for v in datos.aerovias ?? [] { vias[v.designador] = v.puntos }
        lugares = out
    }

    func punto(_ token: String) -> PuntoRuta? {
        let t = token.uppercased()
        if let p = porCodigo[t] { return p }
        if let c = Self.coordenada(t) { return PuntoRuta(codigo: t, nombre: "Posición", lat: c.lat, lon: c.lon) }
        return nil
    }

    /// Los puntos del medio de una aerovía, sin la entrada ni la salida (`tramoDeAerovia`). nil si no pasa por las dos.
    func via(_ designador: String, desde: String, hasta: String) -> [PuntoRuta]? {
        guard let s = vias[designador], let a = s.firstIndex(of: desde), let b = s.firstIndex(of: hasta), a != b else { return nil }
        let codigos = a < b ? Array(s[(a + 1)..<b]) : Array(s[(b + 1)..<a].reversed())
        guard codigos.count <= 30 else { return nil }
        let puntos = codigos.compactMap { porCodigo[$0] }
        return puntos.count == codigos.count ? puntos : nil
    }

    /// El lugar de un punto de la ruta, para saber qué es (y pintarlo): nil si es una coordenada.
    func lugar(de p: PuntoRuta) -> Lugar? {
        guard !p.codigo.contains("/") else { return nil }
        let ahi = lugares.filter { abs($0.lat - p.lat) < 0.002 && abs($0.lon - p.lon) < 0.002 }
        // "FDO" es SADF: si el código no está tal cual, vale el aeródromo de ese lugar.
        return ahi.first { $0.codigo == p.codigo } ?? ahi.first { $0.clase == .aerodromo }
    }

    /// "S34.4091/W58.6847".
    static func coordenada(_ t: String) -> Punto? {
        guard t.range(of: #"^[NS]\d{1,2}(\.\d+)?/[EW]\d{1,3}(\.\d+)?$"#, options: .regularExpression) != nil else { return nil }
        let p = t.split(separator: "/")
        guard let la = Double(p[0].dropFirst()), let lo = Double(p[1].dropFirst()), la <= 90, lo <= 180 else { return nil }
        return Punto(lat: t.hasPrefix("S") ? -la : la, lon: p[1].hasPrefix("W") ? -lo : lo)
    }

    /// Cómo se escribe un lugar en la ruta. Si su código se ubica en otra parte (el VOR EZE y el aeródromo
    /// EZE), va la coordenada: si no, al volver a leer la ruta el punto se correría.
    func puntoDeRuta(_ l: Lugar) -> PuntoRuta {
        if l.clase != .coordenada, let p = porCodigo[l.codigo], Nav.distanciaNm(p.punto, l.punto) < 0.3 {
            return PuntoRuta(codigo: l.codigo, nombre: l.nombre, lat: p.lat, lon: p.lon)
        }
        let token = Self.token(l.lat, l.lon)
        let c = Self.coordenada(token)!
        return PuntoRuta(codigo: token, nombre: l.clase == .coordenada ? "Posición" : "\(l.nombre)", lat: c.lat, lon: c.lon)
    }

    static func token(_ lat: Double, _ lon: Double) -> String {
        "\(lat < 0 ? "S" : "N")\(String(format: "%.4f", abs(lat)))/\(lon < 0 ? "W" : "E")\(String(format: "%.4f", abs(lon)))"
    }

    /// La variación oeste del aeródromo argentino más cercano que la publica, a menos de 150 NM.
    func variacionW(cerca p: Punto) -> Double? {
        var mejor: (Double, Double)?
        let k = cos(p.lat * .pi / 180)
        for (q, v) in variaciones {
            let d = hypot(q.lat - p.lat, (q.lon - p.lon) * k) * 60
            if d < 150, mejor == nil || d < mejor!.0 { mejor = (d, v) }
        }
        return mejor?.1
    }

    /// Los lugares a menos de `nm`, del más cerca al más lejos.
    func cerca(_ p: Punto, nm: Double, clases: Set<Lugar.Clase>) -> [(lugar: Lugar, nm: Double)] {
        let dLat = nm / 60, dLon = nm / 60 / max(0.2, cos(p.lat * .pi / 180))
        return lugares.compactMap { l in
            guard clases.contains(l.clase), abs(l.lat - p.lat) <= dLat, abs(l.lon - p.lon) <= dLon else { return nil }
            let d = Nav.distanciaNm(p, l.punto)
            return d <= nm ? (l, d) : nil
        }
        .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.clase.rawValue < $1.0.clase.rawValue }
    }

    /// Por código o nombre, los exactos primero.
    func buscar(_ texto: String, _ n: Int = 30) -> [Lugar] {
        let q = Self.llano(texto.trimmingCharacters(in: .whitespaces))
        guard q.count >= 2 else { return [] }
        var exactos: [Lugar] = [], porCodigo: [Lugar] = [], porNombre: [Lugar] = []
        for l in lugares {
            if l.codigo == q || self.porCodigo[q].map({ $0.lat == l.lat && $0.lon == l.lon }) == true { exactos.append(l) }
            else if l.codigo.hasPrefix(q) { porCodigo.append(l) }
            else if l.clase != .fix, Self.llano(l.nombre).contains(q) { porNombre.append(l) }
        }
        return Array((exactos + porCodigo + porNombre).prefix(n))
    }

    private static func llano(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).uppercased()
    }
}
