import ActivityKit
import Foundation

/// La Live Activity del vuelo: en la pantalla bloqueada y en la Dynamic Island.
/// Vive en `Compartido/` porque la usan la app (que la empieza y la actualiza) y la extensión
/// `VectorWidgets` (que la dibuja).
struct ActividadVuelo: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var gsKt: Int?
        var altFt: Int?
        /// Si el vuelo se está compartiendo, y cuántos lo miran ahora.
        var compartiendo: Bool
        var mirando: Int
        /// Más de 30 s sin una lectura del GPS.
        var sinGps: Bool
        var aterrizajes: Int
    }

    /// "SADF SADM", o vacío.
    var ruta: String
    /// Cuándo empezó a grabar: el reloj de la pantalla bloqueada cuenta solo desde acá.
    var inicio: Date
}
