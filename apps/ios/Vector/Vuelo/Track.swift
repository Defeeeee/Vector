import Foundation

/*
 El track del vuelo: lo que el GPS va marcando mientras se graba.

 ⚠️ Es el gemelo de `apps/web/src/lib/track-vuelo.ts`, con los mismos números y los mismos
 casos de test (`VectorTests/TrackTests.swift`). La app no repite cálculos de la web salvo
 lo que tiene que correr en el teléfono sin red y en segundo plano (plan 12): esto es eso.
 Un cambio en uno va en los dos.

 - Se ralea: un punto cada 4 s como mucho y sólo si se movió 15 m; quieto, uno por minuto.
   Las lecturas con más de 150 m de error no entran.
 - Se guarda en JSON con el mismo formato que la web: cada punto es
   `[hora en ms, lat, lon, ft | null, kt | null]`.
 - Puro: la hora entra como parámetro.
 */

/// Una lectura del GPS ya pasada a las unidades del avión.
struct Lectura: Equatable {
    var lat: Double
    var lon: Double
    var altitudFt: Double?
    var gsKt: Double?
    var precisionM: Double
    /// Rumbo verdadero sobre el suelo, si el GPS lo sabe.
    var rumbo: Double? = nil
}

struct PuntoTrack: Equatable {
    /// Hora en milisegundos desde 1970, como `Date.now()` en la web.
    var t: Double
    var lat: Double
    var lon: Double
    var altFt: Double?
    var gsKt: Double?
}

extension PuntoTrack: Codable {
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        t = try c.decode(Double.self)
        lat = try c.decode(Double.self)
        lon = try c.decode(Double.self)
        altFt = try c.decodeIfPresent(Double.self)
        gsKt = try c.decodeIfPresent(Double.self)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(t)
        try c.encode(lat)
        try c.encode(lon)
        if let altFt { try c.encode(altFt) } else { try c.encodeNil() }
        if let gsKt { try c.encode(gsKt) } else { try c.encodeNil() }
    }
}

struct TrackVuelo: Codable, Equatable {
    var inicio: Double
    var puntos: [PuntoTrack]
    /// La ruta que escribió el piloto ("SADF SADM"), para el nombre y para Registrar vuelo.
    var ruta: String
    var terminado: Double?
    /// El avión del Hangar elegido al empezar (sólo en la app; la web lo toma del Mapa).
    var avionId: String? = nil
    /// Lo que se había planificado al empezar, para el repaso (sólo en la app, 0.15).
    var plan: PlanVolado? = nil
}

enum Track {
    static let precisionMaximaM = 150.0
    static let cadaMs = 4_000.0
    static let quietoCadaMs = 60_000.0
    static let movidoM = 15.0
    /// Hasta cuánto después del último punto se sigue el mismo track.
    static let seguirTrackMs = 30 * 60_000.0

    static let radioTierraNm = 3440.065

    /// La distancia del círculo máximo (haversine), igual que `distanciaNmPrecisa`.
    static func distanciaNm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = Double.pi / 180
        let dLat = (lat2 - lat1) * r
        let dLon = (lon2 - lon1) * r
        let a = pow(sin(dLat / 2), 2) + cos(lat1 * r) * cos(lat2 * r) * pow(sin(dLon / 2), 2)
        return radioTierraNm * 2 * atan2(sqrt(a), sqrt(1 - a))
    }

    /// Suma una lectura si corresponde; si no, devuelve los mismos puntos.
    static func sumarPunto(_ puntos: [PuntoTrack], _ l: Lectura, _ t: Double) -> [PuntoTrack] {
        guard l.lat.isFinite, l.lon.isFinite, l.precisionM <= precisionMaximaM else { return puntos }
        let nuevo = PuntoTrack(t: t, lat: l.lat, lon: l.lon, altFt: l.altitudFt, gsKt: l.gsKt.map { ($0).rounded() })
        guard let ultimo = puntos.last else { return [nuevo] }
        let dt = t - ultimo.t
        // Si el reloj volvió para atrás, se sigue grabando: si no, quedaba trabado.
        if dt < 0 { return puntos + [nuevo] }
        if dt < cadaMs { return puntos }
        let movido = distanciaNm(ultimo.lat, ultimo.lon, l.lat, l.lon) * 1852 >= movidoM
        if !movido && dt < quietoCadaMs { return puntos }
        return puntos + [nuevo]
    }

    struct Resumen: Equatable {
        var distanciaNm: Double
        var minutos: Double
        var altitudMaxFt: Double?
    }

    static func resumen(_ puntos: [PuntoTrack]) -> Resumen {
        var distancia = 0.0
        var maxima: Double?
        for (i, p) in puntos.enumerated() {
            if i > 0 { distancia += distanciaNm(puntos[i - 1].lat, puntos[i - 1].lon, p.lat, p.lon) }
            if let a = p.altFt, maxima == nil || a > maxima! { maxima = a }
        }
        let minutos = puntos.count > 1 ? (puntos.last!.t - puntos.first!.t) / 60_000 : 0
        return Resumen(distanciaNm: distancia, minutos: minutos, altitudMaxFt: maxima)
    }

    /// ¿Se sigue este track? Si el último punto es de hace menos de 30 minutos.
    static func sigue(_ track: TrackVuelo?, ahora: Double) -> Bool {
        guard let ultimo = track?.puntos.last else { return false }
        return ahora - ultimo.t < seguirTrackMs
    }

    /// Lo guardado, validado: cualquier cosa rara es "no hay".
    static func leer(_ datos: Data?) -> TrackVuelo? {
        guard let datos else { return nil }
        return try? JSONDecoder().decode(TrackVuelo.self, from: datos)
    }

    // MARK: GPX

    private static func iso(_ ms: Double) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    private static func escapar(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// GPX 1.1, con la altura en metros y las horas en UTC.
    static func gpx(_ track: TrackVuelo) -> String {
        let nombre = escapar(track.ruta.isEmpty ? "Vuelo" : track.ruta)
        let puntos = track.puntos.map { p -> String in
            let ele = p.altFt.map { String(format: "<ele>%.1f</ele>", $0 / 3.28084) } ?? ""
            return String(format: "      <trkpt lat=\"%.6f\" lon=\"%.6f\">", p.lat, p.lon) + ele + "<time>\(iso(p.t))</time></trkpt>"
        }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Vector" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata><name>\(nombre)</name><time>\(iso(track.inicio))</time></metadata>
          <trk>
            <name>\(nombre)</name>
            <trkseg>
        \(puntos)
            </trkseg>
          </trk>
        </gpx>

        """
    }

    /// AAAA-MM-DD en la Argentina (UTC−3, sin horario de verano): cuenta, no formato localizado.
    static func fechaArgentina(_ ms: Double) -> String {
        String(iso(ms - 3 * 3_600_000).prefix(10))
    }

    static func extremos(_ ruta: String) -> [String] {
        let partes = ruta.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let primero = partes.first else { return [] }
        return partes.count > 1 ? [primero, partes.last!] : [primero]
    }

    /// `vuelo-2026-11-10-SADF-SADM.gpx`, con la fecha argentina.
    static func nombreDelGpx(_ track: TrackVuelo) -> String {
        let extremos = extremos(track.ruta).map { "-" + $0 }.joined()
        let limpio = String(extremos.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "-" })
        return "vuelo-\(fechaArgentina(track.inicio))\(limpio).gpx"
    }

    // MARK: Despegues y aterrizajes

    /// En el aire con más de 50 kt sostenidos 15 s; en tierra con menos de 35. Un toque y
    /// despegue cuenta como aterrizaje (el libro los cuenta así). Ayuda para el libro.
    static let aireKt = 50.0
    static let tierraKt = 35.0
    static let sostenidoMs = 15_000.0

    struct Movimientos: Equatable {
        var despegues: [Double]
        var aterrizajes: [Double]
        /// Si está en tierra después de haber volado: desde cuándo (ms).
        var enTierraDesde: Double?
        /// Si el último punto está casi quieto (menos de 10 kt).
        var quieto: Bool
    }

    static func movimientos(_ puntos: [PuntoTrack]) -> Movimientos {
        var despegues: [Double] = []
        var aterrizajes: [Double] = []
        var enElAire = false
        var candidato: (aire: Bool, desde: Double)?
        for p in puntos {
            guard let gs = p.gsKt else { continue }
            let quiere: Bool? = gs > aireKt ? true : gs < tierraKt ? false : nil
            guard let quiere, quiere != enElAire else {
                if quiere == enElAire { candidato = nil }
                continue
            }
            if candidato == nil || candidato!.aire != quiere { candidato = (quiere, p.t) }
            if p.t - candidato!.desde >= sostenidoMs {
                enElAire = quiere
                if quiere { despegues.append(candidato!.desde) } else { aterrizajes.append(candidato!.desde) }
                candidato = nil
            }
        }
        let ultimo = puntos.last
        return Movimientos(
            despegues: despegues,
            aterrizajes: aterrizajes,
            enTierraDesde: !enElAire && !aterrizajes.isEmpty ? aterrizajes.last : nil,
            quieto: ultimo?.gsKt.map { $0 < 10 } ?? false
        )
    }
}
