import ActivityKit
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

 **Compartir (0.4.0).** Con un link (`/seguimientos`), cada 15 s manda la última lectura buena a
 `POST /seguimientos/{id}/posicion`, también en segundo plano: el GPS mantiene viva la app. Como
 en la web (`useSeguimientoEnVivo`): sólo la última, nada con más de 150 m de error, y sin señal
 se reintenta con la lectura siguiente (lo que importa es dónde está ahora, no dónde estuvo; el
 track completo queda en el teléfono). Un 410 es que el link terminó: se deja de mandar.

 **La Live Activity (0.4.0).** Se empieza con "Empezar a grabar" (iOS sólo deja empezarla con la
 app adelante) y se actualiza desde acá cada 15 s como mucho.
 */
@MainActor
final class Grabador: ObservableObject {
    enum Estado: Equatable {
        case quieto
        case grabando
        /// El piloto no dio permiso de ubicación, o está apagada.
        case sinPermiso
    }

    struct Compartido: Codable, Equatable {
        var id: String
        var token: String
        var url: URL { Config.tracker.appending(path: "seguir/\(token)") }
    }

    @Published private(set) var estado: Estado = .quieto
    @Published private(set) var track: TrackVuelo?
    @Published private(set) var ultima: Lectura?
    /// Cuándo llegó la última lectura (para decir "sin GPS hace 40 s").
    @Published private(set) var ultimaEn: Date?

    @Published private(set) var compartido: Compartido?
    @Published private(set) var mirando = 0
    @Published private(set) var vistosTotal = 0
    /// Cuándo salió la última posición al link.
    @Published private(set) var enviadaEn: Date?
    /// Algo que el piloto tiene que saber del link ("terminó", "sin señal").
    @Published private(set) var avisoCompartir: String?

    /// La sesión para mandar la posición. La pone la raíz; sin sesión se graba igual.
    weak var sesion: Sesion?

    private var tarea: Task<Void, Never>?
    private var sesionFondo: CLBackgroundActivitySession?
    private var sesionServicio: CLServiceSession?
    private var enviando = false
    private var intentoEn: Date?
    private var actividad: Activity<ActividadVuelo>?
    private var actividadEn: Date?

    private static var archivo: URL { URL.applicationSupportDirectory.appending(path: "track-vuelo.json") }
    private static let claveGrabando = "vector.grabando"
    private static let claveCompartido = "vector.compartido"
    static let cadaEnvio: TimeInterval = 15

    init() {
        track = Track.leer(try? Data(contentsOf: Self.archivo))
        if let d = UserDefaults.standard.data(forKey: Self.claveCompartido) {
            compartido = try? JSONDecoder().decode(Compartido.self, from: d)
        }
        actividad = Activity<ActividadVuelo>.activities.first
        if UserDefaults.standard.bool(forKey: Self.claveGrabando), let t = track, t.terminado == nil,
           Track.sigue(t, ahora: Self.ahoraMs) {
            arrancarGps()
        } else if actividad != nil {
            let a = actividad
            Task { await a?.end(nil, dismissalPolicy: .immediate) }
            actividad = nil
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
    func empezar(ruta: String, avionId: String?, compartir: Compartido? = nil) {
        let ahora = Self.ahoraMs
        let ruta = ruta.uppercased()
        if let t = track, Track.sigue(t, ahora: ahora), t.ruta == ruta {
            track?.terminado = nil
        } else {
            track = TrackVuelo(inicio: ahora, puntos: [], ruta: ruta, terminado: nil, avionId: avionId)
        }
        if let compartir { fijarCompartido(compartir) }
        guardar()
        arrancarGps()
        empezarActividad()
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
        if let c = compartido, let sesion {
            // "Terminó el vuelo" para quien mira: lo manda `/terminar` (como la web).
            Task { await sesion.terminarSeguimiento(c.id) }
        }
        fijarCompartido(nil)
        let a = actividad
        actividad = nil
        Task { await a?.end(nil, dismissalPolicy: .immediate) }
    }

    /// Borra el vuelo grabado (después de bajarlo o registrarlo).
    func descartar() {
        terminar()
        track = nil
        ultima = nil
        try? FileManager.default.removeItem(at: Self.archivo)
    }

    /// Deja de compartir sin dejar de grabar.
    func dejarDeCompartir() {
        if let c = compartido, let sesion { Task { await sesion.terminarSeguimiento(c.id) } }
        fijarCompartido(nil)
        actualizarActividad(forzar: true)
    }

    /// Empieza a compartir con el vuelo ya en marcha.
    func compartir(_ c: Compartido) {
        fijarCompartido(c)
        actualizarActividad(forzar: true)
    }

    private func fijarCompartido(_ c: Compartido?) {
        compartido = c
        mirando = 0
        vistosTotal = 0
        enviadaEn = nil
        avisoCompartir = nil
        if let c, let d = try? JSONEncoder().encode(c) {
            UserDefaults.standard.set(d, forKey: Self.claveCompartido)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.claveCompartido)
        }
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

    /// La posición de referencia para el rumbo cuando el GPS no da curso (pasa con mala señal).
    private var anterior: CLLocation?

    /// Rumbo verdadero entre dos posiciones, si están a más de 30 m (más cerca es ruido).
    private func rumboDesde(_ a: CLLocation?, _ b: CLLocation) -> Double? {
        guard let a, b.distance(from: a) > 30 else { return nil }
        let f1 = a.coordinate.latitude * .pi / 180, f2 = b.coordinate.latitude * .pi / 180
        let dl = (b.coordinate.longitude - a.coordinate.longitude) * .pi / 180
        let y = sin(dl) * cos(f2), x = cos(f1) * sin(f2) - sin(f1) * cos(f2) * cos(dl)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    private func recibir(_ loc: CLLocation) {
        let lectura = Lectura(
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            altitudFt: loc.verticalAccuracy >= 0 ? loc.altitude * 3.28084 : nil,
            gsKt: loc.speed >= 0 ? loc.speed * 1.943844 : nil,
            precisionM: loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : .infinity,
            rumbo: loc.course >= 0 ? loc.course : rumboDesde(anterior, loc)
        )
        if anterior == nil || loc.distance(from: anterior!) > 30 { anterior = loc }
        ultima = lectura
        ultimaEn = loc.timestamp
        if var t = track {
            let antes = t.puntos.count
            t.puntos = Track.sumarPunto(t.puntos, lectura, loc.timestamp.timeIntervalSince1970 * 1000)
            if t.puntos.count != antes {
                track = t
                guardar()
            }
        }
        mandarPosicionSiToca(lectura)
        actualizarActividad()
    }

    // MARK: Compartir

    private func mandarPosicionSiToca(_ l: Lectura) {
        guard let c = compartido, let sesion, !enviando, l.precisionM <= Track.precisionMaximaM else { return }
        if let i = intentoEn, Date.now.timeIntervalSince(i) < Self.cadaEnvio { return }
        enviando = true
        intentoEn = .now
        let p = PosicionEnVivo(
            lat: l.lat, lon: l.lon,
            alt_ft: l.altitudFt.map { Int(min(max($0, -1500), 60000).rounded()) },
            gs_kt: l.gsKt.map { min($0, 1000) },
            track: l.rumbo.map { min($0, 360) }
        )
        Task {
            defer { enviando = false }
            do {
                guard let r = try await sesion.mandarPosicion(c.id, p) else {
                    // 410: el link terminó o venció (12 h, o lo cerró la web).
                    fijarCompartido(nil)
                    avisoCompartir = "El link del vuelo terminó. El vuelo se sigue grabando en el teléfono."
                    actualizarActividad(forzar: true)
                    return
                }
                guard compartido == c else { return }
                enviadaEn = .now
                avisoCompartir = nil
                mirando = r.mirando_ahora ?? 0
                vistosTotal = r.vistos_total ?? vistosTotal
            } catch {
                // Sin señal: se reintenta con la lectura que siga.
                avisoCompartir = "Sin señal: el link muestra la última posición que llegó."
            }
        }
    }

    // MARK: Live Activity

    private func estadoActividad() -> ActividadVuelo.ContentState {
        ActividadVuelo.ContentState(
            gsKt: ultima?.gsKt.map { Int($0.rounded()) },
            altFt: ultima?.altitudFt.map { Int(($0 / 10).rounded()) * 10 },
            compartiendo: compartido != nil,
            mirando: mirando,
            sinGps: ultimaEn.map { Date.now.timeIntervalSince($0) > 30 } ?? false,
            aterrizajes: movimientos.aterrizajes.count
        )
    }

    private func empezarActividad() {
        guard actividad == nil, ActivityAuthorizationInfo().areActivitiesEnabled, let t = track else { return }
        let atributos = ActividadVuelo(ruta: t.ruta, inicio: Date(timeIntervalSince1970: t.inicio / 1000))
        actividad = try? Activity.request(attributes: atributos, content: .init(state: estadoActividad(), staleDate: nil))
        actividadEn = .now
    }

    private func actualizarActividad(forzar: Bool = false) {
        guard let actividad else { return }
        if !forzar, let en = actividadEn, Date.now.timeIntervalSince(en) < Self.cadaEnvio { return }
        actividadEn = .now
        let estado = estadoActividad()
        Task { await actividad.update(.init(state: estado, staleDate: Date.now.addingTimeInterval(120))) }
    }

    // MARK: Archivos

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
