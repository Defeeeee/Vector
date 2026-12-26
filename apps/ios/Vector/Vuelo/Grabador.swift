import ActivityKit
import CoreLocation
import Foundation
import UIKit
import UserNotifications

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

 **La navegación (0.5.0).** Con cada lectura, acá y no en la pantalla (así anda con el teléfono
 bloqueado): el próximo punto de la ruta, el aviso de espacios aéreos (con vibración y, con la app
 atrás, una notificación) y con quién hablás, todo con `EnVuelo.swift` y el paquete de
 `DatosParaVolar`, sin red. Los cronómetros de tramo y tanque se guardan como la hora en que
 arrancaron (como `lib/cronometros.ts`): si iOS cierra la app, al volver siguen bien.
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

    // La navegación (0.5.0).
    @Published private(set) var ruta: [PuntoRuta] = []
    @Published private(set) var proximo = 0
    /// Del primer aeródromo del AIP de la ruta: para dar los rumbos en magnético.
    @Published private(set) var variacionW: Double?
    /// Lo que se escribió en la ruta y no se pudo ubicar.
    @Published private(set) var sinUbicar: [String] = []
    @Published private(set) var aviso: Aviso.Estado?
    @Published private(set) var dependencia: Dependencia?
    /// A quién llamás después y dónde, sobre lo que queda de ruta.
    @Published private(set) var siguienteDependencia: CambioDeDependencia?
    /// Cuándo empezar a bajar para el destino (0.15), y dónde queda eso en la ruta.
    @Published private(set) var descenso: Descenso.Guia?
    @Published private(set) var puntoDeBajada: Punto?
    private var bajadaDicha = false
    @Published private(set) var tramoDesde: Date?
    @Published private(set) var tanqueDesde: Date?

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
    private static let claveRuta = "vector.ruta"
    private static let claveCronometros = "vector.cronometros"
    private var navegadoEn: Date?
    private var siguienteEn: Date?
    /// La última que se dijo por voz, y la que espera quedarse quieta para decirse.
    private var dependenciaDicha: String?
    private var dependenciaPorDecir: (clave: String, desde: Date)?
    private var envioRuta: Task<Void, Never>?

    private struct RutaGuardada: Codable {
        var puntos: [PuntoRuta]
        var proximo: Int
        var variacionW: Double?
        var sinUbicar: [String]
    }

    private struct Cronometros: Codable { var tramo: Date?; var tanque: Date? }
    static let cadaEnvio: TimeInterval = 15

    init() {
        track = Track.leer(try? Data(contentsOf: Self.archivo))
        if let d = UserDefaults.standard.data(forKey: Self.claveCompartido) {
            compartido = try? JSONDecoder().decode(Compartido.self, from: d)
        }
        actividad = Activity<ActividadVuelo>.activities.first
        if let d = UserDefaults.standard.data(forKey: Self.claveRuta), let r = try? JSONDecoder().decode(RutaGuardada.self, from: d) {
            ruta = r.puntos; proximo = r.proximo; variacionW = r.variacionW; sinUbicar = r.sinUbicar
        }
        if let d = UserDefaults.standard.data(forKey: Self.claveCronometros), let c = try? JSONDecoder().decode(Cronometros.self, from: d) {
            // Lo de hace más de 12 h es de otro día de vuelo (`leerCronometros`).
            let vale = { (f: Date?) in f.flatMap { Date.now.timeIntervalSince($0) < 12 * 3600 && $0 <= .now ? $0 : nil } }
            tramoDesde = vale(c.tramo); tanqueDesde = vale(c.tanque)
        }
        if UserDefaults.standard.bool(forKey: Self.claveGrabando), let t = track, t.terminado == nil,
           Track.sigue(t, ahora: Self.ahoraMs), Self.quietoMs(t, ahora: Self.ahoraMs) < Self.retomarSiQuietoMenosDe {
            arrancarGps()
        } else if UserDefaults.standard.bool(forKey: Self.claveGrabando) {
            // Quedó grabando pero el avión está quieto hace rato (o la app se cerró en tierra): se da
            // por terminado y el GPS no se prende. Antes se retomaba solo cada vez que iOS abría la app
            // y las posiciones en tierra lo mantenían vivo para siempre.
            UserDefaults.standard.set(false, forKey: Self.claveGrabando)
            if track != nil, track?.terminado == nil { track?.terminado = track?.puntos.last?.t ?? Self.ahoraMs; guardar(); VuelosGrabados.guardar(track!) }
            let a = actividad
            Task { await a?.end(nil, dismissalPolicy: .immediate) }
            actividad = nil
        } else if actividad != nil {
            let a = actividad
            Task { await a?.end(nil, dismissalPolicy: .immediate) }
            actividad = nil
        }
        // Cerrar la app (deslizarla en el selector) apaga el GPS: sin la sesión de fondo, iOS no la
        // vuelve a abrir. Si se reabre en vuelo, se retoma; en tierra, se da por terminado (arriba).
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apagarGps() }
        }
        #if DEBUG
        // Para probar con `simctl location` sin tocar la pantalla: VECTOR_GRABAR=SADF SADM.
        if let ruta = Config.desarrollo("VECTOR_GRABAR"), estado == .quieto {
            empezar(ruta: ruta, avionId: nil)
            Task {
                let r = await RutaEscrita.resolver(ruta, datos: DatosParaVolar.shared.datos)
                self.fijarRuta(r.puntos, proximo: 0, variacionW: r.variacionW, sinUbicar: r.sinUbicar)
                self.track?.avionId = "a1"
                self.track?.plan = PlanVolado(puntos: r.puntos, minutos: zip(r.puntos, r.puntos.dropFirst()).map { Nav.distanciaNm($0.punto, $1.punto) / 95 * 60 }, altitudFt: 3000, vientos: r.puntos.dropFirst().map { _ in Viento(direccion: 180, velocidad: 15) })
            }
        }
        #endif
    }

    static var ahoraMs: Double { Date.now.timeIntervalSince1970 * 1000 }

    var movimientos: Track.Movimientos { Track.movimientos(track?.puntos ?? []) }

    /// Empieza un vuelo, o sigue el anterior si terminó hace menos de 30 min y es la misma ruta.
    func empezar(ruta: String, avionId: String?, compartir: Compartido? = nil, resuelta: RutaEscrita.Resultado? = nil, plan: PlanVolado? = nil) {
        let ahora = Self.ahoraMs
        let ruta = ruta.uppercased()
        if let resuelta {
            fijarRuta(resuelta.puntos, proximo: 0, variacionW: resuelta.variacionW, sinUbicar: resuelta.sinUbicar)
        } else if let t = track, Track.sigue(t, ahora: ahora), t.ruta == ruta {
            // Sigue el vuelo anterior: la ruta guardada sirve.
        } else {
            fijarRuta([], proximo: 0, variacionW: nil, sinUbicar: [])
        }
        pedirPermisoDeAvisos()
        if let t = track, Track.sigue(t, ahora: ahora), t.ruta == ruta {
            track?.terminado = nil
        } else {
            track = TrackVuelo(inicio: ahora, puntos: [], ruta: ruta, terminado: nil, avionId: avionId, plan: plan)
        }
        if let compartir { fijarCompartido(compartir) }
        guardar()
        arrancarGps()
        empezarActividad()
    }

    /// Suelta el GPS y las sesiones de fondo sin terminar el track.
    private func apagarGps() {
        tarea?.cancel()
        tarea = nil
        sesionFondo?.invalidate()
        sesionFondo = nil
        sesionServicio?.invalidate()
        sesionServicio = nil
    }

    /// Hace cuánto el avión no se mueve (GS de 10 kt o más) según el track; sin movimiento, desde el
    /// primer punto. Sólo de la app: la web no graba con la pantalla apagada.
    static func quietoMs(_ t: TrackVuelo, ahora: Double) -> Double {
        let movio = t.puntos.last { ($0.gsKt ?? 0) >= 10 }?.t ?? t.puntos.first?.t ?? ahora
        return ahora - movio
    }
    /// Al reabrir, se retoma sólo si se movió en los últimos 20 minutos (está volando o rodando).
    static let retomarSiQuietoMenosDe = 20 * 60_000.0
    /// Grabando, 45 minutos quieto en el mismo lugar termina solo: se olvidó de tocar Terminar.
    static let terminarSiQuieto: TimeInterval = 45 * 60
    private var quietoDesde: (en: Date, lat: Double, lon: Double)?

    func terminar() {
        apagarGps()
        quietoDesde = nil
        UserDefaults.standard.set(false, forKey: Self.claveGrabando)
        if track != nil, track?.terminado == nil { track?.terminado = Self.ahoraMs }
        guardar()
        if let track { VuelosGrabados.guardar(track) }
        estado = .quieto
        descenso = nil; puntoDeBajada = nil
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
        fijarRuta([], proximo: 0, variacionW: nil, sinUbicar: [])
        siguienteDependencia = nil; dependenciaDicha = nil; dependenciaPorDecir = nil
        tramoDesde = nil; tanqueDesde = nil; guardarCronometros()
        if let track { VuelosGrabados.borrar(track) }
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
        var lectura = Lectura(
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            altitudFt: loc.verticalAccuracy >= 0 ? loc.altitude * 3.28084 : nil,
            gsKt: loc.speed >= 0 ? loc.speed * 1.943844 : nil,
            precisionM: loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : .infinity,
            rumbo: loc.course >= 0 ? loc.course : rumboDesde(anterior, loc)
        )
        #if DEBUG
        // `simctl location` no da altura.
        if let a = Config.desarrollo("VECTOR_ALTURA").flatMap(Double.init) { lectura.altitudFt = a }
        #endif
        if anterior == nil || loc.distance(from: anterior!) > 30 { anterior = loc }
        ultima = lectura
        ultimaEn = loc.timestamp
        if (lectura.gsKt ?? 0) >= 10 || quietoDesde.map({ Track.distanciaNm($0.lat, $0.lon, lectura.lat, lectura.lon) * 1852 > 300 }) ?? true {
            quietoDesde = (loc.timestamp, lectura.lat, lectura.lon)
        } else if let q = quietoDesde, loc.timestamp.timeIntervalSince(q.en) > Self.terminarSiQuieto {
            terminar()
            return
        }
        navegar(lectura)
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
            aterrizajes: movimientos.aterrizajes.count,
            proximo: textoProximo(),
            aviso: aviso.map { Aviso.texto($0.aviso) }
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

    // MARK: Navegación

    var puntoProximo: PuntoRuta? { ruta.indices.contains(proximo) ? ruta[proximo] : nil }

    /// "SADM · 12 NM · 8 min", para la Live Activity.
    private func textoProximo() -> String? {
        guard let p = puntoProximo, let l = ultima else { return nil }
        let h = Ruta.hacia(Punto(lat: l.lat, lon: l.lon), p.punto, l.gsKt)
        return "\(p.codigo) · \(Int(h.distanciaNm.rounded())) NM" + (h.eteMin.map { " · \(Ruta.duracionCorta($0))" } ?? "")
    }

    private func fijarRuta(_ puntos: [PuntoRuta], proximo: Int, variacionW: Double?, sinUbicar: [String]) {
        ruta = puntos
        self.proximo = proximo
        self.variacionW = variacionW
        self.sinUbicar = sinUbicar
        bajadaDicha = false; descenso = nil; puntoDeBajada = nil
        guardarRuta()
    }

    private func guardarRuta() {
        if ruta.isEmpty && sinUbicar.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.claveRuta)
        } else if let d = try? JSONEncoder().encode(RutaGuardada(puntos: ruta, proximo: proximo, variacionW: variacionW, sinUbicar: sinUbicar)) {
            UserDefaults.standard.set(d, forKey: Self.claveRuta)
        }
    }

    private func navegar(_ l: Lectura) {
        let p = Punto(lat: l.lat, lon: l.lon)
        if ruta.count > 1 {
            let n = Ruta.proximo(ruta.map(\.punto), p, proximo)
            if n != proximo {
                proximo = n
                guardarRuta()
                siguienteEn = nil
                if volandoDeVerdad(l) {
                    let h = Ruta.hacia(p, ruta[n].punto, l.gsKt)
                    let v = DatosParaVolar.shared.catalogo.variacionW(cerca: p)
                    Voz.shared.decir(Frases.proximo(ruta[n], nm: h.distanciaNm, rumbo: v.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT))
                }
            }
        }
        guard let datos = DatosParaVolar.shared.datos else { return }
        // Cada 2 s alcanza: el horizonte del aviso es de 3 min.
        if let en = navegadoEn, Date.now.timeIntervalSince(en) < 2 { return }
        navegadoEn = .now
        verLaBajada(l, p)
        let lv = LecturaVuelo(lat: l.lat, lon: l.lon, altitudFt: l.altitudFt, gsKt: l.gsKt, trackT: l.rumbo)
        let antes = aviso?.aviso.espacioId
        aviso = Aviso.sostener(aviso, Aviso.calcular(lv, datos), lv, .now, datos)
        if let a = aviso?.aviso, a.espacioId != antes {
            alertar(a)
            Voz.shared.decir(Frases.espacio(a))
            if let d = a.dependencia { dependenciaDicha = Frecuencias.clave(.init(tipo: .torre, donde: "", distintivo: d.distintivo, mhz: d.mhz)) }
            actualizarActividad(forzar: true)
        } else if antes != nil && aviso == nil {
            actualizarActividad(forzar: true)
        }
        dependencia = EnVuelo.dependencias(p, l.altitudFt, datos).first
        decirDependencia(l)
        // Recorre lo que queda de ruta: cada 10 s alcanza.
        if siguienteEn.map({ Date.now.timeIntervalSince($0) >= 10 }) ?? true {
            siguienteEn = .now
            siguienteDependencia = ruta.isEmpty ? nil : Frecuencias.siguiente(p, l.altitudFt, resto: Array(ruta[min(proximo, ruta.count - 1)...]), datos)
        }
    }

    /// Sólo si el destino es un aeródromo con elevación: sin ella no se sabe hasta dónde bajar.
    private func verLaBajada(_ l: Lectura, _ p: Punto) {
        let ayudas = AyudasDeVuelo.shared, puntos = ruta.map(\.punto)
        let g = ruta.count > 1 ? ruta.last.flatMap { DatosParaVolar.shared.aerodromo($0.codigo) }.flatMap { a in
            Descenso.calcular(altitudFt: l.altitudFt, objetivoFt: ayudas.altitudDeCircuito(a), alDestinoNm: Ruta.alDestino(p, puntos, proximo), gsKt: l.gsKt, fpm: ayudas.fpm)
        } : nil
        descenso = g
        puntoDeBajada = g.flatMap { Ruta.punto(a: $0.faltaNm, desde: p, puntos, proximo) }
        // Si ya viene bajando, no hace falta decirlo.
        guard let g, g.faltaMin <= 1, !bajadaDicha else { return }
        bajadaDicha = true
        if (Navegar.vario(track?.puntos ?? [], .now) ?? 0) > -200 { Voz.shared.decir(Frases.bajar(g, en: ruta[ruta.count - 1])) }
    }

    /// El viento del plan en el tramo más cercano; de un plan de hace horas, no.
    var vientoDelPlan: Viento? {
        guard let t = track, let v = t.plan?.vientos, let l = ultima, Self.ahoraMs - t.inicio < 4 * 3_600_000,
              let (i, _) = RutaEditable.tramoCercano(t.plan!.puntos.map(\.punto), Punto(lat: l.lat, lon: l.lon)), v.indices.contains(i) else { return nil }
        return v[i]
    }

    /// Rodando o parado no se habla.
    private func volandoDeVerdad(_ l: Lectura) -> Bool { (l.gsKt ?? 0) >= 35 }

    /// El cambio de frecuencia, cuando lleva 8 s firme (en el borde de un espacio el GPS entra y sale) y si el
    /// aviso de entrada no lo dijo recién.
    private func decirDependencia(_ l: Lectura) {
        guard let d = dependencia else { return }
        let c = Frecuencias.clave(d)
        guard c != dependenciaDicha else { dependenciaPorDecir = nil; return }
        guard let q = dependenciaPorDecir, q.clave == c else { dependenciaPorDecir = (c, .now); return }
        guard Date.now.timeIntervalSince(q.desde) >= 8 else { return }
        let primera = dependenciaDicha == nil
        dependenciaDicha = c
        dependenciaPorDecir = nil
        // Con una entrada ya avisada, "fuera de espacio controlado" confunde.
        if d.tipo == .claseG, aviso != nil { return }
        if !primera, volandoDeVerdad(l), let t = Frases.frecuenciaNueva(d) { Voz.shared.decir(t) }
    }

    private func pedirPermisoDeAvisos() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Vibra y, con la app atrás o el teléfono bloqueado, manda una notificación.
    private func alertar(_ a: AvisoEspacio) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        guard UIApplication.shared.applicationState != .active else { return }
        let c = UNMutableNotificationContent()
        c.title = "Espacio aéreo adelante"
        c.body = Aviso.texto(a)
        c.sound = .default
        c.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "espacio-\(a.espacioId)", content: c, trigger: nil))
    }

    /// La ruta cambiada en vuelo (`RutaActiva`): un directo, un punto movido con el dedo, uno menos.
    /// Sin `proximo`, se va al final del tramo más cercano.
    func cambiarRuta(_ nueva: RutaEditable, proximo p: Int? = nil) {
        guard estado != .quieto else { return }
        let puntos = nueva.puntos
        let aqui = ultima.map { Punto(lat: $0.lat, lon: $0.lon) }
        let i = p ?? aqui.map { RutaEditable.proximoTrasCambio(puntos.map(\.punto), $0) } ?? 0
        fijarRuta(puntos, proximo: min(max(0, i), max(0, puntos.count - 1)),
                  variacionW: puntos.first.flatMap { DatosParaVolar.shared.catalogo.variacionW(cerca: $0.punto) } ?? variacionW,
                  sinUbicar: nueva.sinUbicar)
        siguienteEn = nil
        let codigos = nueva.paradas.map(\.token)
        if var t = track, !codigos.isEmpty {
            t.ruta = Self.rutaDelTrack(t.ruta, codigos)
            track = t
            guardar()
        }
        if let c = compartido, let sesion {
            // Arrastrar un punto cambia la ruta varias veces seguidas: se manda la última.
            envioRuta?.cancel()
            envioRuta = Task {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await sesion.cambiarRutaSeguimiento(c.id, ruta: codigos.joined(separator: " "), puntos: puntos)
            }
        }
        aviso = nil
        actualizarActividad(forzar: true)
    }

    /// `rutaDelTrack`: la salida original y el destino de ahora (una coordenada no es un aeródromo del libro).
    static func rutaDelTrack(_ antes: String, _ nueva: [String]) -> String {
        let salida = antes.split(separator: " ").first.map(String.init)
        let esCoord = nueva.first.map { $0.range(of: #"^[NS]\d{1,2}(\.\d+)?/[EW]\d{1,3}(\.\d+)?$"#, options: .regularExpression) != nil } ?? false
        let sinPosicion = esCoord ? Array(nueva.dropFirst()) : nueva
        guard let salida else { return sinPosicion.joined(separator: " ") }
        return ([salida] + (sinPosicion.first == salida ? Array(sinPosicion.dropFirst()) : sinPosicion)).joined(separator: " ")
    }

    func elegirProximo(_ i: Int) {
        guard ruta.indices.contains(i) else { return }
        proximo = i
        guardarRuta()
        actualizarActividad(forzar: true)
    }

    // MARK: Cronómetros

    func arrancarTramo() { tramoDesde = .now; guardarCronometros() }
    func pararTramo() { tramoDesde = nil; guardarCronometros() }
    func cambieDeTanque() { tanqueDesde = .now; guardarCronometros() }
    func olvidarTanque() { tanqueDesde = nil; guardarCronometros() }

    private func guardarCronometros() {
        if let d = try? JSONEncoder().encode(Cronometros(tramo: tramoDesde, tanque: tanqueDesde)) {
            UserDefaults.standard.set(d, forKey: Self.claveCronometros)
        }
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
    static func archivoGpx(_ track: TrackVuelo) -> URL? {
        let url = URL.temporaryDirectory.appending(path: Track.nombreDelGpx(track))
        do {
            try Track.gpx(track).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Lo que el formulario nativo precarga (0.7): la ruta, la fecha, el avión y los aterrizajes del
    /// GPS, **sin horarios** (el libro va con los del tacómetro), como `urlRegistrar` del Mapa de la web.
    static func prellenado(_ track: TrackVuelo) -> PrellenadoVuelo {
        let extremos = Track.extremos(track.ruta)
        let aterrizajes = Track.movimientos(track.puntos).aterrizajes.count
        return PrellenadoVuelo(fecha: Track.fechaArgentina(track.inicio), origen: extremos.first, destino: extremos.last,
                               avionId: track.avionId, aterrizajes: aterrizajes > 0 ? aterrizajes : nil)
    }
}
