import Foundation
import SwiftUI

/// La ruta en la que se está trabajando, una sola para toda la app: se arma en tierra y se cambia en
/// vuelo con las mismas herramientas (el Mapa, la lista, el texto). Queda guardada en el teléfono.
///
/// En vuelo, cada cambio va también al `Grabador`: el próximo punto, el aviso de espacios, el track y
/// el link compartido salen de la ruta nueva.
@MainActor
final class RutaActiva: ObservableObject {
    static let shared = RutaActiva()

    @Published private(set) var ruta = RutaEditable()
    @Published var avionId: String? { didSet { guardar() } }
    @Published var altitudFt: Double = 3000 { didSet { if altitudFt != oldValue { vientos = nil; guardar() } } }
    /// La hora de salida elegida; nil = dentro de un rato (`HoraDeSalida.efectiva`).
    @Published var salida: Date? { didSet { if salida != oldValue { vientos = nil; guardar() } } }
    /// El aeródromo de alternativa del plan.
    @Published var alternativa: String? { didSet { guardar() } }
    @Published private(set) var ubicando = false
    /// Los cambios que se pueden deshacer (`TOPE_HISTORIA` de la web).
    @Published private(set) var historia: [RutaEditable] = []
    /// Sube cuando hay que encuadrar la ruta en el mapa (al escribirla o cargarla, no al editarla con el dedo).
    @Published private(set) var encuadre = 0
    /// El viento pronosticado de cada tramo; nil si no se pidió o la ruta cambió.
    @Published var vientos: [Viento?]?

    weak var grabador: Grabador?

    private static let clave = "vector.rutaActiva"
    private struct Guardada: Codable { var ruta: RutaEditable; var avionId: String?; var altitudFt: Double; var salida: Date?; var alternativa: String? }

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.clave), let g = try? JSONDecoder().decode(Guardada.self, from: d) {
            ruta = g.ruta; avionId = g.avionId; altitudFt = g.altitudFt; salida = g.salida; alternativa = g.alternativa
        }
    }

    private func guardar() {
        if let d = try? JSONEncoder().encode(Guardada(ruta: ruta, avionId: avionId, altitudFt: altitudFt, salida: salida, alternativa: alternativa)) {
            UserDefaults.standard.set(d, forKey: Self.clave)
        }
    }

    var puntos: [PuntoRuta] { ruta.puntos }
    private var volando: Bool { grabador?.estado != .quieto && grabador != nil }

    private func aplicar(_ nueva: RutaEditable, proximo: Int? = nil, anotar: Bool = true) {
        guard nueva != ruta else { return }
        if anotar { historia = (historia + [ruta]).suffix(10) }
        // Otro destino, otra alternativa.
        if ruta.puntos.last != nueva.puntos.last { alternativa = nil }
        ruta = nueva
        vientos = nil
        guardar()
        if volando { grabador?.cambiarRuta(nueva, proximo: proximo) }
    }

    /// Edita con una operación de `RutaEditable`.
    func editar(_ cambio: (inout RutaEditable) -> Void) {
        var r = ruta
        cambio(&r)
        aplicar(r)
    }

    func deshacer() {
        guard let antes = historia.popLast() else { return }
        aplicar(antes, anotar: false)
    }

    func borrar() { aplicar(RutaEditable()) }

    /// La ruta escrita: se ubica con el catálogo del teléfono y, si falta algo, con la red.
    func escribir(_ texto: String) async {
        ubicando = true
        defer { ubicando = false }
        var paradas = await RutaEscrita.paradas(texto, catalogo: DatosParaVolar.shared.catalogo)
        // Lo que ya estaba queda como estaba: un punto que se había ubicado con red, o la "Posición".
        for i in paradas.indices where !paradas[i].esVia {
            if let ya = ruta.paradas.first(where: { $0.token == paradas[i].token && !$0.esVia && !$0.sinUbicar }) { paradas[i] = ya }
        }
        aplicar(RutaEditable(paradas: paradas))
        // En el aire el mapa sigue al avión: no se le corre por editar.
        if !volando { encuadre += 1 }
    }

    func encuadrar() { encuadre += 1 }

    func directoA(_ p: PuntoRuta) {
        guard let g = grabador, let l = g.ultima else { return }
        var r = ruta
        r.directoA(p, desde: Punto(lat: l.lat, lon: l.lon), proximo: g.proximo)
        aplicar(r, proximo: 1)
    }

    /// Toma la ruta con la que el grabador ya está volando (la app se reabrió en el aire).
    func adoptarDelGrabador() {
        guard let g = grabador, g.estado != .quieto, ruta.vacia, !g.ruta.isEmpty else { return }
        ruta = RutaEditable(paradas: g.ruta.map { .init(token: $0.codigo, puntos: [$0]) })
    }

    var resuelta: RutaEscrita.Resultado {
        let p = puntos
        return .init(puntos: p, sinUbicar: ruta.sinUbicar, variacionW: p.first.flatMap { DatosParaVolar.shared.catalogo.variacionW(cerca: $0.punto) })
    }
}

/// Un tramo de la planilla: distancia, rumbo, y con avión (y viento), tiempo y litros.
struct TramoRuta: Identifiable {
    var id: Int
    var desde: PuntoRuta
    var hasta: PuntoRuta
    var nm: Double
    /// Magnético si `magnetico`; la derrota, no el rumbo corregido.
    var derrota: Double
    var magnetico: Bool
    var gsKt: Double?
    var minutos: Double?
    var litros: Double?
    var viento: Viento?
}

struct Viento: Codable, Equatable {
    /// De dónde viene, verdadero.
    var direccion: Double
    var velocidad: Double
}

enum Planilla {
    /// GS con viento (`windTriangle` de `lib/aviation.ts`). nil si el viento no deja seguir la derrota.
    static func gs(tas: Double, derrotaT: Double, viento: Viento) -> Double? {
        let a = (viento.direccion - derrotaT) * .pi / 180
        let s = viento.velocidad * sin(a) / tas
        guard abs(s) <= 1 else { return nil }
        let g = tas * cos(asin(s)) - viento.velocidad * cos(a)
        return g > 0 ? g : nil
    }

    static func tramos(_ puntos: [PuntoRuta], avion: Avion?, vientos: [Viento?]?, catalogo: Catalogo) -> [TramoRuta] {
        guard puntos.count > 1 else { return [] }
        let tas = avion?.cruise_tas_kt ?? 0, consumo = avion?.fuel_burn_lph ?? 0
        return (1..<puntos.count).map { i in
            let a = puntos[i - 1], b = puntos[i]
            let nm = Nav.distanciaNm(a.punto, b.punto), t = Nav.rumboVerdadero(a.punto, b.punto)
            let v = catalogo.variacionW(cerca: a.punto)
            let viento = vientos.flatMap { $0.indices.contains(i - 1) ? $0[i - 1] : nil }
            let gs: Double? = tas > 0 ? (viento.map { gs(tas: tas, derrotaT: t, viento: $0) } ?? tas) : nil
            let min = gs.map { nm / $0 * 60 }
            return TramoRuta(id: i, desde: a, hasta: b, nm: nm, derrota: v.map { Nav.aMagnetico(t, $0) } ?? t, magnetico: v != nil,
                             gsKt: gs, minutos: min, litros: consumo > 0 ? min.map { $0 / 60 * consumo } : nil, viento: viento)
        }
    }

    struct Totales { var nm: Double; var minutos: Double?; var litros: Double? }
    /// Con un tramo sin tiempo, el total no se da: sería menos de lo que es.
    static func totales(_ t: [TramoRuta]) -> Totales {
        Totales(nm: t.reduce(0) { $0 + $1.nm },
                minutos: t.allSatisfy { $0.minutos != nil } && !t.isEmpty ? t.reduce(0) { $0 + $1.minutos! } : nil,
                litros: t.allSatisfy { $0.litros != nil } && !t.isEmpty ? t.reduce(0) { $0 + $1.litros! } : nil)
    }

    /// "SADM", y una coordenada como "Punto".
    static func nombreCorto(_ p: PuntoRuta) -> String {
        guard p.codigo.contains("/") else { return p.codigo }
        return p.nombre.isEmpty || p.nombre == "Posición" ? "Punto" : p.nombre
    }

    static func rumbo(_ r: Double) -> String { String(format: "%03d°", Int(r.rounded()) % 360) }
}
