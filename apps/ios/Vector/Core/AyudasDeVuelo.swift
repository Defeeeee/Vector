import Foundation

/// Lo que el piloto fija para las ayudas en vuelo (0.15) y lo que se calcula con eso: el circuito de cada aeródromo y
/// hasta dónde llega planeando. Queda en el teléfono.
@MainActor
final class AyudasDeVuelo: ObservableObject {
    static let shared = AyudasDeVuelo()

    /// A cuánto baja.
    @Published var fpm: Double { didSet { UserDefaults.standard.set(fpm, forKey: "vector.descenso.fpm") } }
    /// La altura de circuito donde no hay una publicada.
    @Published var alturaCircuito: Double { didSet { UserDefaults.standard.set(alturaCircuito, forKey: "vector.circuito.alturaFt") } }
    /// Por avión, del manual.
    @Published var planeos: [String: Planeo.Avion] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(planeos), forKey: "vector.planeo") } }
    /// La cabecera elegida a mano. No se guarda: mañana el viento es otro.
    @Published var elegidas: [String: String] = [:]

    @Published private(set) var alcance: Planeo.Alcance?
    /// Por código de aeródromo. Sin entrada = no se calculó.
    @Published private(set) var llegadas: [String: Planeo.Llegada] = [:]
    /// El viento con el que se calculó; nil = sin viento.
    @Published private(set) var conViento: Viento?
    private var calculando = false

    private init() {
        let u = UserDefaults.standard
        fpm = u.object(forKey: "vector.descenso.fpm") as? Double ?? Descenso.fpmDeEntrada
        alturaCircuito = u.object(forKey: "vector.circuito.alturaFt") as? Double ?? 1000
        planeos = u.data(forKey: "vector.planeo").flatMap { try? JSONDecoder().decode([String: Planeo.Avion].self, from: $0) } ?? [:]
        #if DEBUG
        // "9,65" para el avión a1.
        if let p = Config.desarrollo("VECTOR_PLANEO")?.split(separator: ",").compactMap({ Double($0) }), p.count == 2 { planeos["a1"] = .init(relacion: p[0], velocidadKt: p[1]) }
        #endif
    }

    func planeo(_ avionId: String?) -> Planeo.Avion? { avionId.flatMap { planeos[$0] }.flatMap { $0.sirve ? $0 : nil } }

    // MARK: Circuito

    /// La cabecera elegida o, si no, la del viento del METAR más cercano. nil = que elija el piloto.
    func cabecera(_ a: DatosVuelo.Aerodromo) -> String? {
        if let e = elegidas[a.codigo] { return e }
        let v = TiempoEnElMapa.shared.cerca(Punto(lat: a.lat, lon: a.lon), nm: 30).flatMap { $0.0.vigente ? $0.0.viento : nil }
        return v.flatMap { Circuito.porViento(a, de: $0.de, kt: $0.kt)?.cabecera }
    }

    func circuito(_ a: DatosVuelo.Aerodromo) -> Circuito? {
        cabecera(a).flatMap { Circuito.de(a, cabecera: $0, general: DatosParaVolar.shared.datos?.circuitoGeneral, alturaHabitual: alturaCircuito) }
    }

    /// La altitud a la que se llega al circuito, sea cual sea la cabecera. nil sin la elevación.
    func altitudDeCircuito(_ a: DatosVuelo.Aerodromo) -> Double? {
        Circuito.cabeceras(a).first.flatMap { Circuito.de(a, cabecera: $0.nombre, general: nil, alturaHabitual: alturaCircuito)?.altitudFt }
    }

    // MARK: Planeo

    func olvidarPlaneo() { if alcance != nil { alcance = nil }; if !llegadas.isEmpty { llegadas = [:] } }

    func calcularPlaneo(_ l: Lectura?, avionId: String?, viento: Viento?) async {
        guard !calculando else { return }
        guard let l, let alt = l.altitudFt, let a = planeo(avionId) else { olvidarPlaneo(); return }
        calculando = true
        defer { calculando = false }
        let p = Punto(lat: l.lat, lon: l.lon)
        let rayos = stride(from: 0.0, to: 360, by: 7.5).map { Planeo.rayo(p, alt, $0, a, viento) }
        var terreno: [[Double?]] = []
        for r in rayos { terreno.append(await Relieve.shared.alturas(r.map(\.punto))) }
        let nuevo = Planeo.alcance(p, rayos, terreno)
        var ll: [String: Planeo.Llegada] = [:]
        for c in Ruta.cercanos(p, DatosParaVolar.shared.datos?.aerodromos ?? [], 12) {
            let r = Planeo.rayo(p, alt, c.rumboT, a, viento, hastaNm: c.distanciaNm)
            ll[c.aerodromo.codigo] = Planeo.llegada(r, await Relieve.shared.alturas(r.map(\.punto)), elevacionFt: c.aerodromo.elevacionFt)
        }
        // Con la lectura perdida mientras se calculaba, no vale.
        guard !Task.isCancelled else { return }
        alcance = nuevo; llegadas = ll; conViento = viento
    }
}

/// Los vuelos grabados, uno por archivo: los del teléfono, no se suben.
enum VuelosGrabados {
    private static var carpeta: URL { URL.applicationSupportDirectory.appending(path: "vuelos") }
    private static func archivo(_ t: TrackVuelo) -> URL { carpeta.appending(path: "\(Int(t.inicio)).json") }

    /// Uno que ni salió de la plataforma no se guarda.
    static func guardar(_ t: TrackVuelo) {
        guard t.puntos.count > 20, Track.resumen(t.puntos).distanciaNm > 2, let d = try? JSONEncoder().encode(t) else { return }
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        try? d.write(to: archivo(t), options: .atomic)
    }

    static func borrar(_ t: TrackVuelo) { try? FileManager.default.removeItem(at: archivo(t)) }

    /// Del más nuevo al más viejo.
    static func todos() -> [TrackVuelo] {
        ((try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? [])
            .compactMap { Track.leer(try? Data(contentsOf: $0)) }.sorted { $0.inicio > $1.inicio }
    }
}
