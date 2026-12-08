import AppIntents
import SwiftUI
import WidgetKit

/// Lo que piden los atajos (Siri, Spotlight, el botón de Acción) a la app abierta. `PrincipalView`
/// lo escucha y navega; un pedido que llega antes de que la vista exista queda guardado.
@MainActor
final class Atajos: ObservableObject {
    enum Pedido: Equatable { case registrar, volar, mapa, resumen }
    static let shared = Atajos()
    @Published var pedido: Pedido?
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
