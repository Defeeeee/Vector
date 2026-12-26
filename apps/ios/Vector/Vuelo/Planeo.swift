import Foundation

struct Viento: Codable, Equatable {
    /// De dónde viene, verdadero.
    var direccion: Double
    var velocidad: Double

    /// GS con este viento (`windTriangle` de `lib/aviation.ts`). nil si no deja seguir la derrota.
    func gs(tas: Double, derrotaT: Double) -> Double? {
        let a = (direccion - derrotaT) * .pi / 180
        let s = velocidad * sin(a) / tas
        guard abs(s) <= 1 else { return nil }
        let g = tas * cos(asin(s)) - velocidad * cos(a)
        return g > 0 ? g : nil
    }
}

/// Hasta dónde llegás planeando (0.15). La relación y la velocidad las copia el piloto del manual de su avión:
/// Vector no trae las de ninguno. Descuenta el terreno; no cuenta el viraje, la hélice ni un margen.
enum Planeo {
    struct Avion: Codable, Equatable {
        /// Avanza `relacion` por cada unidad que baja.
        var relacion: Double = 0
        var velocidadKt: Double = 0
        var sirve: Bool { relacion >= 3 && relacion <= 60 && velocidadKt >= 30 && velocidadKt <= 150 }
    }
    struct Paso: Equatable { var punto: Punto; var nm: Double; var alturaFt: Double }

    static let pasoNm = 0.2

    /// Por dónde vas bajando en esa dirección, hasta el nivel del mar o `hastaNm`.
    static func rayo(_ p: Punto, _ altFt: Double, _ rumboT: Double, _ a: Avion, _ v: Viento?, hastaNm: Double = .infinity, paso: Double = pasoNm) -> [Paso] {
        guard a.sirve, let gs = v.map({ $0.gs(tas: a.velocidadKt, derrotaT: rumboT) }) ?? a.velocidadKt else { return [] }
        // Lo que baja por milla recorrida sobre el suelo.
        let porNm = 6076.12 / a.relacion * a.velocidadKt / gs
        var out: [Paso] = [], d = min(paso, hastaNm)
        while true {
            let h = altFt - porNm * d
            out.append(Paso(punto: Nav.puntoDesde(p, rumboT, d), nm: d, alturaFt: h))
            if h <= 0 || d >= hastaNm || d > 60 { return out }
            d = min(d + paso, hastaNm)
        }
    }

    struct Alcance: Equatable {
        var borde: [Punto]
        /// false si en alguna dirección se cortó porque no se sabe el terreno.
        var completo: Bool
    }

    /// Cada rayo llega hasta donde toca el terreno. Con un paso sin dato se corta ahí: más allá no se sabe.
    static func alcance(_ p: Punto, _ rayos: [[Paso]], _ terreno: [[Double?]]) -> Alcance {
        var completo = true
        let borde = zip(rayos, terreno).map { r, t -> Punto in
            var ultimo = p
            for (x, h) in zip(r, t) {
                guard let h else { completo = false; break }
                if x.alturaFt <= h { break }
                ultimo = x.punto
            }
            return ultimo
        }
        return Alcance(borde: borde, completo: completo)
    }

    enum Llegada: Equatable { case con(Double), no, nose }

    /// Con cuánta altura llegás a un aeródromo; `terreno` es el del rayo que va hacia él.
    static func llegada(_ rayo: [Paso], _ terreno: [Double?], elevacionFt: Double?) -> Llegada {
        guard let fin = rayo.last else { return .no }
        var falta = false
        // El último tramo es el aeródromo mismo: ahí vale su elevación.
        for (x, h) in zip(rayo, terreno).dropLast() where fin.nm - x.nm > 0.3 {
            guard let h else { falta = true; continue }
            if x.alturaFt <= h { return .no }
        }
        guard let suelo = elevacionFt ?? terreno.last ?? nil else { return .nose }
        if fin.alturaFt <= suelo { return .no }
        return falta ? .nose : .con(fin.alturaFt - suelo)
    }
}
