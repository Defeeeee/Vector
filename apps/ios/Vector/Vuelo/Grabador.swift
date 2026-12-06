import CoreLocation
import Foundation

/*
 El grabador del vuelo: el GPS con la app en segundo plano y la pantalla bloqueada.

 - `CLLocationUpdate.liveUpdates(.airborne)` da las posiciones; `CLBackgroundActivitySession`
   las sigue dando con la app atrás (con el indicador azul), y con eso **alcanza el permiso
   "mientras se usa"**: no se pide "siempre". `CLServiceSession` pide el permiso la primera vez.
 - El track se escribe en un archivo de la app con cada punto nuevo: si iOS mata la app, al
   volver se sigue el mismo track si el último punto es de hace menos de 30 min.
 - Si la app se cerró grabando, al abrirse retoma sola (`grabando` queda guardado), porque el
   piloto no se va a acordar de volver a tocar "Empezar" en el aire.
 */
@MainActor
final class Grabador: ObservableObject {
    enum Estado: Equatable {
        case quieto
        case grabando
        /// El piloto no dio permiso de ubicación, o está apagada.
        case sinPermiso
    }

    @Published private(set) var estado: Estado = .quieto
    @Published private(set) var track: TrackVuelo?
    @Published private(set) var ultima: Lectura?
    /// Cuándo llegó la última lectura (para decir "sin GPS hace 40 s").
    @Published private(set) var ultimaEn: Date?

    private var tarea: Task<Void, Never>?
    private var sesionFondo: CLBackgroundActivitySession?
    private var sesionServicio: CLServiceSession?

    private static var archivo: URL {
        URL.applicationSupportDirectory.appending(path: "track-vuelo.json")
    }
    private static let claveGrabando = "vector.grabando"

    init() {
        track = Track.leer(try? Data(contentsOf: Self.archivo))
        if UserDefaults.standard.bool(forKey: Self.claveGrabando), let t = track, t.terminado == nil,
           Track.sigue(t, ahora: Self.ahoraMs) {
            arrancarGps()
        }
        #if DEBUG
        // Para probar con `simctl location` sin tocar la pantalla: VECTOR_GRABAR=SADF SADM.
        if let ruta = ProcessInfo.processInfo.environment["VECTOR_GRABAR"], estado == .quieto {
            empezar(ruta: ruta, avionId: nil)
        }
        #endif
    }

    static var ahoraMs: Double { Date.now.timeIntervalSince1970 * 1000 }

    var movimientos: Track.Movimientos { Track.movimientos(track?.puntos ?? []) }

    /// Empieza un vuelo, o sigue el anterior si terminó hace menos de 30 min y es la misma ruta.
    func empezar(ruta: String, avionId: String?) {
        let ahora = Self.ahoraMs
        if let t = track, Track.sigue(t, ahora: ahora), t.ruta == ruta {
            track?.terminado = nil
        } else {
            track = TrackVuelo(inicio: ahora, puntos: [], ruta: ruta.uppercased(), terminado: nil, avionId: avionId)
        }
        guardar()
        arrancarGps()
    }

    func terminar() {
        tarea?.cancel()
        tarea = nil
        sesionFondo?.invalidate()
        sesionFondo = nil
        sesionServicio?.invalidate()
        sesionServicio = nil
        UserDefaults.standard.set(false, forKey: Self.claveGrabando)
        if track != nil, track?.terminado == nil { track?.terminado = Self.ahoraMs }
        guardar()
        estado = .quieto
    }

    /// Borra el vuelo grabado (después de bajarlo o registrarlo).
    func descartar() {
        terminar()
        track = nil
        ultima = nil
        try? FileManager.default.removeItem(at: Self.archivo)
    }

    private func arrancarGps() {
        guard tarea == nil else { return }
        estado = .grabando
        UserDefaults.standard.set(true, forKey: Self.claveGrabando)
        sesionServicio = CLServiceSession(authorization: .whenInUse)
        sesionFondo = CLBackgroundActivitySession()
        tarea = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.airborne) {
                    guard let self, !Task.isCancelled else { break }
                    if update.authorizationDenied || update.authorizationDeniedGlobally {
                        self.estado = .sinPermiso
                        continue
                    }
                    if self.estado == .sinPermiso { self.estado = .grabando }
                    if let loc = update.location { self.recibir(loc) }
                }
            } catch {
                // El stream sólo termina por cancelación: no hay nada que hacer.
            }
        }
    }

    private func recibir(_ loc: CLLocation) {
        let lectura = Lectura(
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            altitudFt: loc.verticalAccuracy >= 0 ? loc.altitude * 3.28084 : nil,
            gsKt: loc.speed >= 0 ? loc.speed * 1.943844 : nil,
            precisionM: loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : .infinity,
            rumbo: loc.course >= 0 ? loc.course : nil
        )
        ultima = lectura
        ultimaEn = loc.timestamp
        guard var t = track else { return }
        let antes = t.puntos.count
        t.puntos = Track.sumarPunto(t.puntos, lectura, loc.timestamp.timeIntervalSince1970 * 1000)
        if t.puntos.count != antes {
            track = t
            guardar()
        }
    }

    private func guardar() {
        guard let track else { return }
        do {
            try FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(track).write(to: Self.archivo, options: .atomic)
        } catch {
            // Sin espacio en disco: el track sigue en memoria mientras la app viva.
        }
    }

    /// El GPX en un archivo temporal, para la hoja de compartir.
    func archivoGpx() -> URL? {
        guard let track else { return nil }
        let url = URL.temporaryDirectory.appending(path: Track.nombreDelGpx(track))
        do {
            try Track.gpx(track).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Registrar vuelo en la web con la ruta, la fecha, el avión y los aterrizajes del GPS.
    /// **Sin horarios**: el libro va con los del tacómetro. Igual que `urlRegistrar` del Mapa.
    func urlRegistrar() -> URL? {
        guard let track else { return nil }
        var c = URLComponents(url: Config.web.appending(path: "dashboard/log-flight"), resolvingAgainstBaseURL: false)
        var q = [URLQueryItem(name: "prefill", value: "true"), URLQueryItem(name: "date", value: Track.fechaArgentina(track.inicio))]
        let extremos = Track.extremos(track.ruta)
        if !extremos.isEmpty { q.append(URLQueryItem(name: "route", value: extremos.joined(separator: " "))) }
        if let a = track.avionId { q.append(URLQueryItem(name: "aircraft_id", value: a)) }
        let aterrizajes = Track.movimientos(track.puntos).aterrizajes.count
        if aterrizajes > 0 { q.append(URLQueryItem(name: "landings", value: String(aterrizajes))) }
        c?.queryItems = q
        return c?.url
    }
}
