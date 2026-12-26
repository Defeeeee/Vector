import Foundation

/// La hora de salida del plan (0.14). Sin elegir —o si la elegida ya pasó—, dentro de media hora, en
/// múltiplos de cinco minutos: moverse minuto a minuto pediría el pronóstico todo el tiempo.
enum HoraDeSalida {
    static let pordefecto: TimeInterval = 30 * 60
    /// Una salida atrasada sigue siendo la elegida un rato: el piloto está en plataforma.
    static let tolerancia: TimeInterval = 20 * 60

    static func efectiva(_ elegida: Date?, ahora: Date) -> Date {
        if let e = elegida, e > ahora.addingTimeInterval(-tolerancia) { return e }
        let t = ahora.addingTimeInterval(pordefecto).timeIntervalSince1970
        return Date(timeIntervalSince1970: (t / 300).rounded(.up) * 300)
    }

    static func correr(_ d: Date, minutos: Double, ahora: Date) -> Date {
        max(ahora, d.addingTimeInterval(minutos * 60))
    }
}
