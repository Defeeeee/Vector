import Foundation

/*
 La ruta que se arma tocando el mapa (0.11), en tierra y en vuelo. Puro: sin pantalla y sin red.

 Una ruta es una lista de **paradas**: lo que se escribe ("SADF", "A306", "S34.4/W58.6") con los
 puntos que aporta. Una aerovía aporta los del medio. Los índices que usa el mapa son los de `puntos`
 (la lista ya abierta); cada edición los lleva a su parada.

 Editar adentro o al lado de una aerovía la abre en sus puntos: "UGIMI A306 EZE" sin EZE ya no
 significa nada.

 Es el gemelo de `rutaDirectoA`, `rutaConAlFinal` y `proximoTrasCambio` de `lib/ruta-en-vuelo.ts`.
 */
struct RutaEditable: Codable, Equatable {
    struct Parada: Codable, Equatable {
        var token: String
        var puntos: [PuntoRuta]
        var esVia = false
        var sinUbicar = false
    }

    var paradas: [Parada] = []
    static let maximo = 30

    /// Cada punto con la parada de la que sale, sin repetir dos iguales seguidos.
    private var abiertos: [(punto: PuntoRuta, parada: Int)] {
        var out: [(PuntoRuta, Int)] = []
        for (k, p) in paradas.enumerated() {
            for q in p.puntos {
                if let u = out.last?.0, u.codigo == q.codigo, abs(u.lat - q.lat) < 1e-6 { continue }
                out.append((q, k))
            }
        }
        return out
    }

    var puntos: [PuntoRuta] { abiertos.map(\.punto) }
    var texto: String { paradas.map(\.token).joined(separator: " ") }
    var sinUbicar: [String] { paradas.filter(\.sinUbicar).map(\.token) }
    var vacia: Bool { paradas.isEmpty }

    private static func parada(_ p: PuntoRuta) -> Parada { Parada(token: p.codigo, puntos: [p]) }

    /// Abre en puntos las aerovías que están en la parada `k` o pegadas a ella, y devuelve la ruta nueva.
    private func abriendoVias(junto k: Int) -> RutaEditable {
        var r = RutaEditable()
        for (i, p) in paradas.enumerated() {
            if p.esVia && abs(i - k) <= 1 { r.paradas += p.puntos.map(Self.parada) } else { r.paradas.append(p) }
        }
        return r
    }

    private func paradaDe(_ punto: Int) -> Int? { abiertos.indices.contains(punto) ? abiertos[punto].parada : nil }

    /// Prepara la edición del punto `i`: con las aerovías de al lado abiertas, `i` sigue siendo el mismo punto.
    private func lista(para i: Int) -> (RutaEditable, Int)? {
        guard let k = paradaDe(i) else { return nil }
        let r = abriendoVias(junto: k)
        return r.paradaDe(i).map { (r, $0) }
    }

    mutating func agregarAlFinal(_ p: PuntoRuta) {
        guard paradas.count < Self.maximo, paradas.last?.token != p.codigo else { return }
        paradas.append(Self.parada(p))
    }

    /// Entre el punto `i` y el siguiente.
    mutating func insertar(_ p: PuntoRuta, despuesDe i: Int) {
        guard paradas.count < Self.maximo, let l = lista(para: i) else { return }
        var r = l.0
        let k = l.1
        guard r.paradas[k].token != p.codigo, !(k + 1 < r.paradas.count && r.paradas[k + 1].token == p.codigo) else { return }
        r.paradas.insert(Self.parada(p), at: k + 1)
        self = r
    }

    /// Donde menos alarga la ruta (o al final, si alargarla cuesta lo mismo que seguir de largo).
    mutating func agregarDondeConviene(_ p: PuntoRuta, desde: Int = 0) {
        let q = puntos
        guard q.count > 1 else { return agregarAlFinal(p) }
        var mejor = q.count - 1
        var costo = Nav.distanciaNm(q[q.count - 1].punto, p.punto)
        for i in max(0, desde)..<(q.count - 1) {
            let c = Nav.distanciaNm(q[i].punto, p.punto) + Nav.distanciaNm(p.punto, q[i + 1].punto) - Nav.distanciaNm(q[i].punto, q[i + 1].punto)
            if c < costo { costo = c; mejor = i }
        }
        mejor == q.count - 1 ? agregarAlFinal(p) : insertar(p, despuesDe: mejor)
    }

    mutating func reemplazar(_ i: Int, por p: PuntoRuta) {
        guard let l = lista(para: i) else { return }
        var r = l.0
        let k = l.1
        r.paradas[k] = Self.parada(p)
        self = r.sinRepetidosSeguidos()
    }

    mutating func quitar(_ i: Int) {
        guard let l = lista(para: i) else { return }
        var r = l.0
        let k = l.1
        r.paradas.remove(at: k)
        self = r.sinRepetidosSeguidos()
    }

    /// Reordenar desde la lista de puntos (los índices de `onMove`): abre todas las aerovías.
    mutating func mover(de origen: IndexSet, a destino: Int) {
        var q = puntos
        let movidos = origen.sorted().compactMap { q.indices.contains($0) ? q[$0] : nil }
        let antes = origen.filter { $0 < destino }.count
        for i in origen.sorted(by: >) where q.indices.contains(i) { q.remove(at: i) }
        q.insert(contentsOf: movidos, at: min(q.count, max(0, destino - antes)))
        self = RutaEditable(paradas: q.map(Self.parada)).sinRepetidosSeguidos()
    }

    // MARK: por parada (las burbujas del editor: una aerovía es una sola)

    /// El primer punto que aporta una parada, en los índices de `puntos`. nil si no aporta ninguno propio.
    func punto(deParada k: Int) -> Int? { abiertos.firstIndex { $0.parada == k } }
    /// De qué parada es un punto.
    func parada(dePunto i: Int) -> Int? { paradaDe(i) }

    mutating func quitarParada(_ k: Int) {
        guard paradas.indices.contains(k) else { return }
        var r = paradas[k].esVia ? self : abriendoVias(junto: k)
        // Al abrir las aerovías de al lado, la parada se corre: se la busca por su punto.
        let i = paradas[k].esVia ? k : (punto(deParada: k).flatMap { r.paradaDe($0) } ?? k)
        guard r.paradas.indices.contains(i) else { return }
        r.paradas.remove(at: i)
        self = r.sinRepetidosSeguidos()
    }

    /// La corre `cuanto` lugares. Las aerovías pegadas se abren: sin su entrada ya no significan nada.
    mutating func correrParada(_ k: Int, _ cuanto: Int) {
        guard paradas.indices.contains(k), paradas.indices.contains(k + cuanto) else { return }
        guard paradas.contains(where: \.esVia) else {
            paradas.insert(paradas.remove(at: k), at: k + cuanto)
            self = sinRepetidosSeguidos()
            return
        }
        guard let i = punto(deParada: k) else { return }
        let destino = i + cuanto
        guard puntos.indices.contains(destino) else { return }
        mover(de: IndexSet(integer: i), a: cuanto > 0 ? destino + 1 : destino)
    }

    /// Dónde va lo que se escribe en el editor.
    enum Lugar: Equatable { case alFinal, antes(Int), despues(Int), enLugarDe(Int) }

    /// La ruta escrita con lo nuevo puesto en su lugar.
    func texto(con nuevos: [String], en donde: Lugar) -> String {
        var t = paradas.map(\.token)
        switch donde {
        case .alFinal: t += nuevos
        case .antes(let k): t.insert(contentsOf: nuevos, at: max(0, min(k, t.count)))
        case .despues(let k): t.insert(contentsOf: nuevos, at: max(0, min(k + 1, t.count)))
        case .enLugarDe(let k): if t.indices.contains(k) { t.replaceSubrange(k...k, with: nuevos) } else { t += nuevos }
        }
        // "SADF SADF" no es un tramo.
        return t.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.joined(separator: " ")
    }

    mutating func invertir() { paradas.reverse(); for i in paradas.indices where paradas[i].esVia { paradas[i].puntos.reverse() } }

    /// Quitar el punto del medio de "SADF SADM SADF" deja dos SADF seguidos: queda uno.
    private func sinRepetidosSeguidos() -> RutaEditable {
        var r = RutaEditable()
        for p in paradas where r.paradas.last?.token != p.token { r.paradas.append(p) }
        return r
    }

    /// "Directo a": de la posición al punto, con lo que sigue de la ruta si el punto estaba más adelante.
    /// `desde` es el índice del próximo punto: lo ya volado no cuenta.
    mutating func directoA(_ destino: PuntoRuta, desde posicion: Punto, proximo: Int) {
        let aqui = PuntoRuta(codigo: Catalogo.token(posicion.lat, posicion.lon), nombre: "Posición", lat: posicion.lat, lon: posicion.lon)
        let ab = abiertos
        var resto: [Parada] = [Self.parada(destino)]
        if let i = ab.indices.first(where: { $0 >= max(0, proximo) && ab[$0].punto.codigo == destino.codigo }) {
            let k = ab[i].parada
            if paradas[k].esVia {
                // Un punto del medio de una aerovía: desde ahí, sus puntos sueltos hasta la salida.
                resto = ab[i...].filter { $0.parada == k }.map { Self.parada($0.punto) } + paradas[(k + 1)...]
            } else {
                resto = Array(paradas[k...])
            }
        }
        // Una aerovía pegada al destino necesita su entrada, y la tiene: el destino mismo.
        paradas = Array(([Self.parada(aqui)] + resto).prefix(Self.maximo))
    }

    /// A qué punto ir con una ruta que acaba de cambiar: el final del tramo más cercano (`proximoTrasCambio`).
    static func proximoTrasCambio(_ puntos: [Punto], _ posicion: Punto) -> Int {
        guard puntos.count > 1 else { return 0 }
        var mejor = 1, mejorD = Double.infinity
        for i in 1..<puntos.count {
            let d = Nav.aSegmento(posicion, puntos[i - 1], puntos[i]).d
            if d < mejorD - 1e-9 { mejorD = d; mejor = i }
        }
        return mejor
    }

    /// El tramo (índice del punto de salida) más cercano, para engancharlo con el dedo.
    static func tramoCercano(_ puntos: [Punto], _ p: Punto) -> (tramo: Int, nm: Double)? {
        guard puntos.count > 1 else { return nil }
        let todos = (1..<puntos.count).map { ($0 - 1, Nav.aSegmento(p, puntos[$0 - 1], puntos[$0]).d) }
        return todos.min { $0.1 < $1.1 }.map { (tramo: $0.0, nm: $0.1) }
    }
}
