import Foundation

/// Lo que contesta `/api/app/preparar` (`lib/preparar-app.ts`): todo lo que depende de la ruta, el avión y la
/// hora de salida, ya calculado y ya escrito por la web. La app no repite ninguna de esas cuentas.
struct Preparado: Decodable {
    enum Estado: String, Decodable { case ok, mirar, mal, nose }
    struct Item: Decodable, Hashable { let clave: String; let estado: Estado; let titulo: String; let detalle: String?; let codigo: String? }
    struct Altitud: Decodable, Hashable {
        let altitudFt: Double
        let minutos: Double?
        let litros: Double?
        let gsKt: Double?
        let colaKt: Double?
        let cruzadaKt: Double?
        let viento: String?
        let mejor: Bool
        let baja: Bool
        let vfr: Bool?
        let motivo: String?
    }
    struct Sol: Decodable { let puesta: String?; let noche: String?; let margenMin: Double?; let deNoche: Bool }
    struct Combustible: Decodable {
        let vueloL: Double; let alternativaL: Double?; let reservaL: Double; let reservaMin: Double; let minimoL: Double
        let tanqueL: Double?; let sobraMin: Double?
    }
    struct Peso: Decodable { let falta: [String]; let unidad: String?; let despegue: Double?; let maximo: Double?; let avisos: [String] }
    struct Aerodromo: Decodable, Identifiable {
        struct Condicion: Decodable, Hashable { let de: String; let viento: String?; let visibilidad: String?; let nubes: String?; let tiempo: [String] }
        struct Pista: Decodable { let cabecera: String; let frenteKt: Int; let cruzadoKt: Int }
        struct Notam: Decodable, Identifiable {
            struct Simple: Decodable { let titulo: String; let detalle: [String]; let horario: String?; let relevante: Bool }
            let codigo: String; let simple: Simple?; let original: String
            var id: String { codigo + original.prefix(24) }
        }
        struct Notams: Decodable { let afectan: [Notam]; let revisar: [Notam]; let permanentes: Int; let enOtroHorario: Int }
        let rol: String
        let codigo: String
        let nombre: String
        /// nil = no se sabe cuándo pasás (falta el avión): el clima es el de la hora de salida.
        let hora: String?
        let estado: Estado
        let resumen: String
        let peros: [String]
        let condiciones: [Condicion]
        let estacion: String?
        let metar: String?
        let taf: String?
        let pista: Pista?
        /// nil = no se pudieron leer (invariante 2), no "no hay".
        let notams: Notams?
        var id: String { rol + codigo }
    }
    struct PedirNotam: Decodable { let codigo: String; let indicador: String }

    let calculado: String
    let llegada: String?
    let minutos: Double?
    let conViento: Bool
    let altitudes: [Altitud]?
    let sinAltitudes: String?
    let sol: Sol?
    let combustible: Combustible?
    let peso: Peso?
    let aerodromos: [Aerodromo]
    let items: [Item]
    let alternativaNm: Double?
    let vientos: [Viento?]?
    let pedirNotams: [PedirNotam]

    var calculadoEn: Date? { Formato.iso(calculado) }
    var llegadaEn: Date? { llegada.flatMap(Formato.iso) }
}

/// Los mínimos personales: los pone el piloto y se comparan con cada informe. Cero = sin mínimo.
struct Minimos: Codable, Equatable {
    var cruzadoKt: Double = 0
    var techoFt: Double = 0
    var visibilidadM: Double = 0
    var vacios: Bool { cruzadoKt == 0 && techoFt == 0 && visibilidadM == 0 }
}

/// El plan de la ruta activa: qué se pide, lo último que contestó la web y lo que el piloto carga (litros, peso,
/// mínimos). Lo último queda en el teléfono, con su hora, para verlo sin señal.
@MainActor
final class Preparacion: ObservableObject {
    static let shared = Preparacion()

    /// De qué depende la respuesta. Con otra entrada, lo que hay es viejo.
    struct Entrada: Codable, Equatable {
        var puntos: [PuntoRuta]
        var altitudFt: Double
        var salida: Date
        var avionId: String?
        var litros: Double?
        var cargas: [String: Double]?
        var alternativa: String?
        var minimos: Minimos
        /// La hora la eligió el piloto; si no, se corre sola y unos minutos no cambian nada.
        var elegida = false
    }

    @Published private(set) var plan: Preparado?
    @Published private(set) var para: Entrada?
    @Published private(set) var calculando = false
    @Published private(set) var error: String?
    @Published var litros: [String: Double] = [:] { didSet { guardar(litros, "vector.plan.litros") } }
    @Published var cargas: [String: [String: Double]] = [:] { didSet { guardar(cargas, "vector.plan.cargas") } }
    @Published var minimos = Minimos() { didSet { guardar(minimos, "vector.plan.minimos") } }

    private var terreno: (puntos: [PuntoRuta], ft: Double?)?

    private init() {
        litros = Self.leer("vector.plan.litros") ?? [:]
        cargas = Self.leer("vector.plan.cargas") ?? [:]
        minimos = Self.leer("vector.plan.minimos") ?? Minimos()
        if let e = try? Data(contentsOf: Self.archivo("entrada")), let d = try? Data(contentsOf: Self.archivo("plan")),
           let entrada = try? JSONDecoder().decode(Entrada.self, from: e), let p = try? JSONDecoder().decode(Preparado.self, from: d) {
            para = entrada; plan = p
        }
    }

    private static func archivo(_ n: String) -> URL { URL.applicationSupportDirectory.appending(path: "ruta-\(n).json") }
    private func guardar<T: Encodable>(_ v: T, _ clave: String) { UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: clave) }
    private static func leer<T: Decodable>(_ clave: String) -> T? { UserDefaults.standard.data(forKey: clave).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }

    static func borrar() {
        for n in ["entrada", "plan"] { try? FileManager.default.removeItem(at: archivo(n)) }
        for k in ["litros", "cargas", "minimos"] { UserDefaults.standard.removeObject(forKey: "vector.plan.\(k)") }
        shared.plan = nil; shared.para = nil; shared.litros = [:]; shared.cargas = [:]; shared.minimos = Minimos()
    }

    func entrada(_ a: RutaActiva, ahora: Date = .now) -> Entrada {
        Entrada(puntos: a.puntos, altitudFt: a.altitudFt, salida: HoraDeSalida.efectiva(a.salida, ahora: ahora), avionId: a.avionId,
                litros: a.avionId.flatMap { litros[$0] }.flatMap { $0 > 0 ? $0 : nil }, cargas: a.avionId.flatMap { cargas[$0] },
                alternativa: a.alternativa, minimos: minimos, elegida: a.salida == HoraDeSalida.efectiva(a.salida, ahora: ahora))
    }

    /// Lo último calculado, si es de esto mismo. Sin hora elegida la salida se corre sola: hasta 20 minutos es lo mismo.
    func vigente(_ e: Entrada) -> Preparado? {
        guard let p = para, abs(p.salida.timeIntervalSince(e.salida)) < (e.elegida ? 1 : 20 * 60) else { return nil }
        var igual = p
        igual.salida = e.salida
        igual.elegida = e.elegida
        return igual == e ? plan : nil
    }

    /// Si hace falta volver a preguntar: cambió algo o lo que hay ya tiene un rato.
    func vieja(_ e: Entrada, ahora: Date = .now) -> Bool {
        guard let p = vigente(e), let c = p.calculadoEn else { return true }
        return ahora.timeIntervalSince(c) > 15 * 60
    }

    func calcular(_ e: Entrada, sesion: Sesion) async {
        guard e.puntos.count > 1 else { return }
        calculando = true
        defer { if !Task.isCancelled { calculando = false } }
        if terreno?.puntos != e.puntos {
            let corte = await CorteDeRuta.armar(e.puntos, espacios: [])
            guard !Task.isCancelled else { return }
            // Con un tramo sin leer, el más alto podría no ser el más alto: no se dice.
            terreno = (e.puntos, corte.flatMap { $0.terrenoCompleto ? $0.terrenoMaximo?.terrenoFt : nil })
        }
        do {
            var cuerpo = Self.cuerpo(e, terreno: terreno?.ft)
            var (datos, p) = try await sesion.preparar(cuerpo)
            if !p.pedirNotams.isEmpty {
                // Lo que el servidor no tiene al día lo pregunta el teléfono (ANAC le bloquea la entrada).
                var crudos: [String: Any] = [:]
                await withTaskGroup(of: (String, Data?).self) { g in
                    for n in p.pedirNotams { g.addTask { (n.codigo, await AnacDelTelefono.shared.notams(n.indicador)) } }
                    for await (c, d) in g { if let d, let j = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) { crudos[c] = j } }
                }
                if !crudos.isEmpty, !Task.isCancelled {
                    cuerpo["notams"] = crudos
                    (datos, p) = try await sesion.preparar(cuerpo)
                }
            }
            guard !Task.isCancelled else { return }
            plan = p; para = e; error = nil
            try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try? datos.write(to: Self.archivo("plan"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try? JSONEncoder().encode(e).write(to: Self.archivo("entrada"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private static func cuerpo(_ e: Entrada, terreno: Double?) -> [String: Any] {
        func o(_ v: Double?) -> Any { v.flatMap { $0 > 0 ? $0 : nil } ?? NSNull() }
        return [
            "puntos": e.puntos.map { ["codigo": $0.codigo, "nombre": $0.nombre, "lat": $0.lat, "lon": $0.lon] as [String: Any] },
            "altitudFt": e.altitudFt,
            "salida": ISO8601DateFormatter().string(from: e.salida),
            "avionId": e.avionId ?? NSNull() as Any,
            "litros": o(e.litros),
            "cargas": e.cargas ?? NSNull() as Any,
            "alternativa": e.alternativa ?? NSNull() as Any,
            "terrenoFt": terreno ?? NSNull() as Any,
            "minimos": ["cruzadoKt": o(e.minimos.cruzadoKt), "techoFt": o(e.minimos.techoFt), "visibilidadM": o(e.minimos.visibilidadM)],
        ]
    }
}

extension Sesion {
    fileprivate func preparar(_ cuerpo: [String: Any]) async throws -> (Data, Preparado) {
        struct Fallo: Decodable { let error: String? }
        let (d, code) = try await enviarCrudo("POST", Config.web.appending(path: "api/app/preparar"), try JSONSerialization.data(withJSONObject: cuerpo))
        guard code == 200 else { throw ErrorVuelo.servidor((try? JSONDecoder().decode(Fallo.self, from: d))?.error ?? "No se pudo calcular el plan (\(code)).") }
        return (d, try Decodificar.json(Preparado.self, d))
    }
}
