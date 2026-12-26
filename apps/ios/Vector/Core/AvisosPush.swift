import SwiftUI
import UIKit
import UserNotifications

/**
 Los avisos push nativos (APNs, migración 061 del backend): los mismos que el push web de la red, las
 respuestas de la oficina a un plan, la importación del libro y los vuelos que te comparten en el tracker,
 con el mismo texto (lo arma el backend; nunca datos de la bitácora, invariante 14).

 - **El permiso se pide con contexto**, nunca al abrir la app por primera vez: al entrar a la Red o a la
   Actividad, después de mandar un plan a la oficina, o con «Prender los avisos» en Más. Si ya contestó,
   no se vuelve a preguntar (`pedirSiHaceFalta`).
 - **El token se registra en cada arranque con sesión** (Apple lo pide: puede cambiar) en `POST /push/apns`,
   que también actualiza cuándo se lo vio. Se guarda el último para darlo de baja al cerrar sesión
   (`Sesion.cerrarSesion`).
 - **`sandbox` o `produccion`** según cómo se compiló: Debug firma con `aps-environment` development
   (`project.yml`) y sus tokens sólo valen contra el APNs de desarrollo.
 - **Tocar un aviso** abre la pantalla con `Atajos.pedido(paraAviso:)`, que traduce la `url` de la web.
 - **Sólo con el programa pago de Apple** (`disponible`): sin él no se pide el permiso ni se muestra nada.
 */
@MainActor
final class AvisosPush: ObservableObject {
    static let shared = AvisosPush()

    @Published private(set) var permiso: UNAuthorizationStatus = .notDetermined
    /// La pone `RaizView` al arrancar: registrar el token necesita la sesión.
    weak var sesion: Sesion?

    private static let claveToken = "vector.avisos.token"

    /// El último token que el backend aceptó, para darlo de baja al cerrar sesión.
    static var tokenGuardado: String? { UserDefaults.standard.string(forKey: claveToken) }
    static func olvidarToken() { UserDefaults.standard.removeObject(forKey: claveToken) }

    static var entorno: String {
        #if DEBUG
        return "sandbox"
        #else
        return "produccion"
        #endif
    }

    /// Si la app se firmó con `aps-environment` (`VECTOR_PUSH_NATIVO` en `project.yml`). Una cuenta gratis
    /// de Apple no puede: entonces no se pide un permiso que no serviría para nada.
    static let disponible = (Bundle.main.object(forInfoDictionaryKey: "VectorPushNativo") as? String) == "YES"

    var prendidos: Bool { [.authorized, .provisional, .ephemeral].contains(permiso) }

    func leerPermiso() async {
        permiso = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Con la sesión adentro: si ya dio permiso, vuelve a pedir el token (llega a `recibio(token:)`).
    func alEntrar() async {
        guard AvisosPush.disponible else { return }
        await leerPermiso()
        if prendidos { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// La primera vez que tiene sentido (la Red, un plan mandado). Si ya contestó, nada.
    func pedirSiHaceFalta() async {
        guard AvisosPush.disponible else { return }
        await leerPermiso()
        guard permiso == .notDetermined else { return }
        await pedir()
    }

    /// El cartel de iOS. Con un sí, registra el dispositivo.
    func pedir() async {
        guard AvisosPush.disponible else { return }
        let si = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        await leerPermiso()
        if si { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// Apple dio el token: va al backend, a nombre de la cuenta que está adentro.
    func recibio(token datos: Data) {
        let token = datos.map { String(format: "%02x", $0) }.joined()
        Task { await registrar(token) }
    }

    private func registrar(_ token: String) async {
        guard let sesion, sesion.estado == .adentro else { return }
        // Sin red o con el backend sin la migración: el próximo arranque lo vuelve a mandar.
        if (try? await sesion.registrarDispositivo(token: token, entorno: AvisosPush.entorno)) != nil {
            UserDefaults.standard.set(token, forKey: AvisosPush.claveToken)
        }
    }
}

/// Lo que iOS le avisa a la app: el token de APNs y los avisos que llegan o se tocan.
@MainActor
final class DelegadoApp: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ a: UIApplication, supportedInterfaceOrientationsFor v: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : Orientacion.permitidas
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions opciones: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Antes de terminar de arrancar: si la app se abrió tocando un aviso, ese toque llega acá.
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        AvisosPush.shared.recibio(token: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Sin el entitlement (un equipo sin el programa pago) o sin red: sin avisos, lo demás igual.
    }

    // Con el handler y no con las variantes `async`: ésas lo llaman fuera del hilo principal y UIKit
    // aborta al tocar un aviso con la app en segundo plano (pasó en el simulador). Se contesta en el
    // principal, después de anotar el pedido.

    /// Con la app abierta el aviso se muestra igual, salvo que no haya nadie adentro.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler listo: @escaping (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in
            listo(AvisosPush.shared.sesion?.estado == .adentro ? [.banner, .list, .sound] : [])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler listo: @escaping () -> Void) {
        let url = response.notification.request.content.userInfo["url"] as? String
        Task { @MainActor in
            Atajos.shared.abrirAviso(url)
            listo()
        }
    }
}

extension Sesion {
    /// `POST /push/apns` del backend (migración 061): este iPhone, a nombre de esta cuenta.
    func registrarDispositivo(token: String, entorno: String) async throws {
        struct Cuerpo: Encodable { let token: String; let entorno: String; let bundle: String }
        let cuerpo = Cuerpo(token: token, entorno: entorno, bundle: Bundle.main.bundleIdentifier ?? "ar.vectoraero.ios")
        let (_, code) = try await enviar("POST", Config.api.appending(path: "push/apns"), cuerpo: cuerpo)
        guard (200..<300).contains(code) else { throw ErrorVector.servidor(code) }
    }

    /// `POST /push/apns/baja`: este iPhone deja de recibir los avisos de esta cuenta.
    func darDeBajaDispositivo(_ token: String) async throws {
        let (_, code) = try await enviar("POST", Config.api.appending(path: "push/apns/baja"), cuerpo: ["token": token])
        guard (200..<300).contains(code) else { throw ErrorVector.servidor(code) }
    }

    /// «Cerrar sesión»: primero da de baja este iPhone (con la sesión, que todavía sirve y se renueva si
    /// venció la hora), después sale. Si no se puede (sin red), sale igual: la próxima cuenta que entre
    /// en este iPhone se queda con el token.
    func cerrarSesion() async {
        if let token = AvisosPush.tokenGuardado { try? await darDeBajaDispositivo(token) }
        salir()
    }
}

/// Qué puede girar en el iPhone: el Mapa, para volar con el teléfono apaisado. El resto está dibujado en vertical.
@MainActor
enum Orientacion {
    static var permitidas: UIInterfaceOrientationMask = .portrait

    static func permitir(_ pedidas: UIInterfaceOrientationMask) {
        var m = pedidas
        #if DEBUG
        // Para las capturas: `simctl` no gira el simulador.
        if pedidas != .portrait, Config.desarrollo("VECTOR_APAISADO") != nil { m = .landscapeRight }
        #endif
        guard UIDevice.current.userInterfaceIdiom == .phone, permitidas != m else { return }
        permitidas = m
        for case let e as UIWindowScene in UIApplication.shared.connectedScenes {
            e.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            // Al salir del Mapa con el teléfono acostado, vuelve a vertical.
            if m == .portrait && e.interfaceOrientation.isLandscape || m == .landscapeRight { e.requestGeometryUpdate(.iOS(interfaceOrientations: m)) }
        }
    }
}
