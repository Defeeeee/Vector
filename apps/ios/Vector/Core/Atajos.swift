import AppIntents
import SwiftUI
import WidgetKit

/// Lo que piden los atajos (Siri, Spotlight, el botón de Acción) y los avisos push a la app abierta.
/// `PrincipalView` lo escucha y navega; un pedido que llega antes de que la vista exista (la app se abrió
/// tocando un aviso) queda guardado.
@MainActor
final class Atajos: ObservableObject {
    enum Pedido: Equatable {
        case registrar, volar, mapa, resumen
        /// Los de un aviso (`pedido(paraAviso:)`).
        case red, actividad, hangar
        case piloto(String)
        case plan(String)
        /// Lo que la app no tiene (el importador, el vuelo que te compartieron): se abre en el navegador.
        case web(URL)
    }
    static let shared = Atajos()
    @Published var pedido: Pedido?

    /// Tocaron un aviso: abre su pantalla, o sólo la app si la `url` no corresponde a ninguna.
    func abrirAviso(_ url: String?) {
        if let p = Atajos.pedido(paraAviso: url) { pedido = p }
    }

    /**
     La pantalla de un aviso push. El backend manda la `url` de la web (la misma del push web, ver
     `services/avisos.py`, `seguidores.py` e `importaciones_libro.py`) y acá se traduce:

     - `/dashboard/pilotos/actividad` → la Actividad; `/dashboard/pilotos` → la Red;
       `/dashboard/pilotos/<handle>` → ese perfil (aceptó tu solicitud).
     - `/dashboard/plan-de-vuelo/<id>` → ese plan (contestó la oficina).
     - `/dashboard/settings` → el Hangar (aviones traídos del libro).
     - `/vuelo/<token>` (tracker) → el link público del vuelo en el navegador: la app no tiene la vista del
       seguidor, y en el teléfono el tracker web sólo deja pasar `/seguir` sin instalarlo.
     - `/dashboard/log-flight/import?…` → el importador, en vectoraero.ar (no está en la app).

     Sólo rutas relativas: un aviso nunca abre un sitio que no sea Vector. Lo demás (`/dashboard`) abre la
     app y nada más.
     */
    nonisolated static func pedido(paraAviso url: String?) -> Pedido? {
        guard let url, url.hasPrefix("/"), !url.hasPrefix("//"), let c = URLComponents(string: url), c.host == nil else { return nil }
        let partes = c.path.split(separator: "/").map(String.init)
        guard let primera = partes.first else { return nil }
        let seguro = { (s: String) in !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) } }

        if primera == "vuelo" || primera == "seguir", partes.count == 2, seguro(partes[1]) {
            return .web(Config.tracker.appending(path: "seguir").appending(path: partes[1]))
        }
        guard primera == "dashboard", partes.count >= 2 else { return nil }
        switch (partes[1], partes.count) {
        case ("pilotos", 2): return .red
        case ("pilotos", 3) where partes[2] == "actividad": return .actividad
        // Buscar y Publicar cuelgan de la Red en la web; acá son de la Red también.
        case ("pilotos", 3) where ["buscar", "publicar"].contains(partes[2]): return .red
        case ("pilotos", 3) where seguro(partes[2]): return .piloto(partes[2])
        case ("plan-de-vuelo", 3) where seguro(partes[2]): return .plan(partes[2])
        case ("settings", 2): return .hangar
        case ("log-flight", 3) where partes[2] == "import":
            var web = URLComponents(url: Config.web, resolvingAgainstBaseURL: false)
            web?.path = c.path
            web?.queryItems = c.queryItems
            return web?.url.map { .web($0) }
        default: return nil
        }
    }
}

struct RegistrarVueloIntent: AppIntent {
    static let title: LocalizedStringResource = "Registrar un vuelo"
    static let description = IntentDescription("Abre Vector en Registrar vuelo.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        Atajos.shared.pedido = .registrar
        return .result()
    }
}

struct VolarIntent: AppIntent {
    static let title: LocalizedStringResource = "Empezar a volar"
    static let description = IntentDescription("Abre la pantalla de vuelo de Vector.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        Atajos.shared.pedido = .volar
        return .result()
    }
}

struct ResumenIntent: AppIntent {
    static let title: LocalizedStringResource = "Ver mi resumen"
    static let description = IntentDescription("Abre el Resumen y Tu año en vuelo.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        Atajos.shared.pedido = .resumen
        return .result()
    }
}

/// Contesta sin abrir la app, con lo último que leyó Vector y diciendo de cuándo es.
struct PuedoVolarIntent: AppIntent {
    static let title: LocalizedStringResource = "¿Puedo volar hoy?"
    static let description = IntentDescription("Te dice si podés volar según la RAAC, con lo último que leyó Vector.")
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let f = Instantanea.leer() else {
            return .result(dialog: "Todavía no sé. Abrí Vector una vez para que lea tu bitácora.")
        }
        if f.vieja { return .result(dialog: "No lo sé con lo que tengo: Vector no lee tu bitácora desde hace más de un día. Abrila para actualizar.") }
        var texto = f.puede ?? "No tengo datos para decirlo."
        if let s = f.seccion { texto += " (RAAC \(s))" }
        return .result(dialog: "\(texto)")
    }
}

struct MisHorasIntent: AppIntent {
    static let title: LocalizedStringResource = "¿Cuántas horas tengo?"
    static let description = IntentDescription("Tus horas totales, con lo último que leyó Vector.")
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let f = Instantanea.leer(), let h = f.horasTotales else {
            return .result(dialog: "Todavía no sé. Abrí Vector una vez para que lea tu bitácora.")
        }
        var texto = "Tenés \(Instantanea.horas(h)) horas"
        if let v = f.vuelos { texto += " en \(v) vuelos" }
        texto += "."
        if let q = f.queda { texto += " \(q)." }
        return .result(dialog: "\(texto)")
    }
}

struct AtajosDeVector: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PuedoVolarIntent(), phrases: ["¿Puedo volar hoy con \(.applicationName)?", "\(.applicationName), ¿puedo volar hoy?"],
                    shortTitle: "¿Puedo volar hoy?", systemImageName: "checkmark.seal")
        AppShortcut(intent: MisHorasIntent(), phrases: ["¿Cuántas horas tengo en \(.applicationName)?", "Mis horas en \(.applicationName)"],
                    shortTitle: "Mis horas", systemImageName: "clock")
        AppShortcut(intent: RegistrarVueloIntent(), phrases: ["Registrar un vuelo en \(.applicationName)", "Cargar un vuelo en \(.applicationName)"],
                    shortTitle: "Registrar vuelo", systemImageName: "plus")
        AppShortcut(intent: VolarIntent(), phrases: ["Volar con \(.applicationName)", "Empezar a volar con \(.applicationName)"],
                    shortTitle: "Volar", systemImageName: "location.north.line")
        AppShortcut(intent: ResumenIntent(), phrases: ["Mi resumen en \(.applicationName)", "Mi año en \(.applicationName)"],
                    shortTitle: "Resumen", systemImageName: "chart.bar")
    }
}

extension Instantanea {
    /// La foto del inicio para los widgets. Se guarda cada vez que la app lo lee.
    init(_ i: Inicio) {
        var queda: String?
        if let q = i.queda {
            if let s = q.saldoTexto { queda = "Saldo: \(s)" }
            else if let r = q.restan { queda = "Te faltan \(Instantanea.horas(r)) h" }
        }
        self.init(tono: i.estado?.tono.rawValue ?? "neutro", puede: i.estado?.puede, seccion: i.estado?.seccion,
                  horasTotales: i.carrera?.total, ultimos30: i.carrera?.ultimos30, vuelos: i.carrera?.vuelos, queda: queda, leidaEn: .now)
    }

    static func actualizar(con i: Inicio) {
        let nueva = Instantanea(i)
        var anterior = leer()
        anterior?.leidaEn = nueva.leidaEn
        nueva.guardar()
        // Sólo se recargan si cambió algo más que la hora, para no gastar el presupuesto de recargas.
        if anterior != nueva { WidgetCenter.shared.reloadAllTimelines() }
    }
}
