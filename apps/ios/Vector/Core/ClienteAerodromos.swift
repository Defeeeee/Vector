import Foundation

/// La ficha de un aeródromo ya leída por la web (`/api/app/aerodromo`, `lib/aerodromo-app.ts`): la app
/// no repite los lectores del METAR, el TAF ni los NOTAM, sólo los dibuja.
struct FichaAerodromo: Decodable {
    struct Ficha: Decodable {
        struct Aip: Decodable { let edicion: String; let vigenteDesde: String }
        struct Carta: Decodable, Hashable { let letra: String; let titulo: String; let edicion: String; let url: String }
        let uso: String
        let control: String
        let estado: String
        let trafico: String
        let fir: String
        let combustible: String
        let pistas: [String]
        let radio: [String]
        let telefonos: [String]
        let normasParticulares: String
        let aip: Aip?
        let cartas: [Carta]
    }
    struct Notams: Decodable {
        struct Simple: Decodable { let tipo: String; let titulo: String; let detalle: [String]; let horario: String?; let relevante: Bool }
        struct Item: Decodable, Identifiable {
            let codigo: String
            let desde: String
            let hasta: String
            let original: String
            let simple: Simple?
            var id: String { codigo + original.prefix(20) }
        }
        let fuente: String?
        let capturadoEn: String?
        let actualizacion: String?
        /// nil = no se pudieron consultar (invariante 2), no "no hay".
        let items: [Item]?
    }
    struct Clima: Decodable {
        struct Estacion: Decodable { let icao: String; let nombre: String; let distanciaNm: Int }
        struct Cabecera: Decodable, Hashable { let nombre: String; let frente: Int; let cruzado: Int; let lado: String; let cruzadoRafaga: Int? }
        struct Franja: Decodable, Hashable {
            let como: String
            let desde: String
            let hasta: String
            let categoria: String?
            let viento: String?
            let visibilidad: String?
            let nubes: String?
            let tiempo: [String]
            let texto: String
        }
        let estacion: Estacion?
        let metar: String
        let observadoEn: String?
        let categoria: String?
        let significado: String?
        let viento: String?
        let vientoDetalle: String?
        let visibilidad: String?
        let nubes: String?
        let tiempo: [String]
        let techoFt: Int?
        let tempC: Double?
        let rocioC: Double?
        let qnhHpa: Double?
        let densidadFt: Int?
        let cabeceras: [Cabecera]
        let pistasConocidas: Bool
        let taf: String?
        let franjas: [Franja]
    }
    struct PedirleAAnac: Decodable { let madhel: Bool; let notams: Bool }

    let icao: String
    let local: String?
    let nombre: String
    let ciudad: String
    let elevacionFt: Double?
    let lat: Double?
    let lon: Double?
    let ficha: Ficha?
    let notams: Notams
    let clima: Clima?
    let indicador: String
    let pedirleAAnac: PedirleAAnac
}

enum ErrorFicha: LocalizedError {
    case noLaConocemos, sinRed
    var errorDescription: String? {
        switch self {
        case .noLaConocemos: "No conocemos ese aeródromo."
        case .sinRed: "Sin conexión: no pudimos traer la ficha."
        }
    }
}

enum ClienteAerodromos {
    /// La ficha: primero con lo que tiene el servidor y, si le falta MADHEL o los NOTAM, con lo que el
    /// teléfono le pregunte a ANAC (el servidor está bloqueado; ver `AnacDelTelefono`).
    static func ficha(_ icao: String) async throws -> FichaAerodromo {
        let base = try await pedirFicha(URLRequest(url: url(icao)))
        guard base.pedirleAAnac.madhel || base.pedirleAAnac.notams else { return base }
        async let m = base.pedirleAAnac.madhel ? AnacDelTelefono.shared.madhel(base.indicador) : nil
        async let n = base.pedirleAAnac.notams ? AnacDelTelefono.shared.notams(base.indicador) : nil
        let (madhel, notams) = await (m, n)
        guard madhel != nil || notams != nil else { return base }
        var req = URLRequest(url: Config.web.appending(path: "api/app/aerodromo"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Lo de ANAC va tal cual: lo interpreta la web (`leerMadhel`, `leerNotams`), no la app.
        let crudo: (Data?) -> Any = { $0.flatMap { try? JSONSerialization.jsonObject(with: $0, options: [.fragmentsAllowed]) } ?? NSNull() }
        req.httpBody = try JSONSerialization.data(withJSONObject: ["icao": base.icao, "madhel": crudo(madhel), "notams": crudo(notams)])
        return (try? await pedirFicha(req)) ?? base
    }

    private static func url(_ icao: String) -> URL {
        var c = URLComponents(url: Config.web.appending(path: "api/app/aerodromo"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "icao", value: icao)]
        return c.url!
    }

    private static func pedirFicha(_ req: URLRequest) async throws -> FichaAerodromo {
        var r = req
        r.timeoutInterval = 25
        let (d, resp): (Data, URLResponse)
        do { (d, resp) = try await URLSession.shared.data(for: r) } catch { throw ErrorFicha.sinRed }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { throw ErrorFicha.noLaConocemos }
        guard code == 200 else { throw ErrorVector.servidor(code) }
        return try Decodificar.json(FichaAerodromo.self, d)
    }
}

/// MADHEL y los NOTAM **preguntándole el teléfono del piloto a ANAC**, como el navegador en la web
/// (`lib/anac-navegador.ts`): ANAC bloquea las IPs de nuestros servidores y contesta a la del piloto.
///
/// **Se le pregunta lo menos posible** (`lib/anac-vigencia.ts`): sólo lo que el servidor no tiene al día
/// (`pedirleAAnac`), y lo traído se reusa —MADHEL 24 h, los NOTAM 15 min— desde la cache del teléfono.
/// Un pedido que no contesta en 6 s es "no se pudo", nunca un reintento.
///
/// En desarrollo (`VECTOR_API_URL` apuntando al backend falso) no se le pregunta nada: las pruebas
/// no tienen que llegarle a ANAC.
actor AnacDelTelefono {
    static let shared = AnacDelTelefono()

    private static let vigenciaMadhel: TimeInterval = 24 * 3600
    private static let vigenciaNotams: TimeInterval = 15 * 60
    private var enCurso: [String: Task<Data?, Never>] = [:]

    private var carpeta: URL {
        let u = URL.cachesDirectory.appending(path: "anac")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func madhel(_ indicador: String) async -> Data? {
        let ind = indicador.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? indicador
        return await obtener("madhel", indicador, Self.vigenciaMadhel) {
            URLRequest(url: URL(string: "https://datos.anac.gob.ar/madhel/api/v2/airports/\(ind)/")!)
        }
    }

    func notams(_ indicador: String) async -> Data? {
        await obtener("notams", indicador, Self.vigenciaNotams) {
            var r = URLRequest(url: URL(string: "https://ais.anac.gob.ar/notam/json")!)
            r.httpMethod = "POST"
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            r.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            let valor = indicador.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? indicador
            r.httpBody = Data("indicador=\(valor)".utf8)
            return r
        }
    }

    private func obtener(_ tipo: String, _ indicador: String, _ vigencia: TimeInterval, _ pedido: () -> URLRequest) async -> Data? {
        if Config.desarrollo("VECTOR_API_URL") != nil { return nil }
        let archivo = carpeta.appending(path: "\(tipo)-\(indicador.filter(\.isLetter)).json")
        let guardado = try? Data(contentsOf: archivo)
        let edad = (try? archivo.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { Date.now.timeIntervalSince($0) }
        if let guardado, let edad, edad < vigencia { return guardado }

        let clave = "\(tipo):\(indicador)"
        let tarea = enCurso[clave] ?? {
            var r = pedido()
            r.timeoutInterval = 6
            r.cachePolicy = .reloadIgnoringLocalCacheData
            let t = Task<Data?, Never> {
                guard let (d, resp) = try? await URLSession.shared.data(for: r),
                      (resp as? HTTPURLResponse)?.statusCode == 200,
                      (try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])) != nil else { return nil }
                return d
            }
            enCurso[clave] = t
            return t
        }()
        let valor = await tarea.value
        enCurso[clave] = nil
        if let valor {
            try? valor.write(to: archivo, options: .atomic)
            return valor
        }
        // ANAC no contestó: lo último guardado, de hasta 48 h, como hace la web sin señal.
        if let guardado, let edad, edad < 48 * 3600 { return guardado }
        return nil
    }
}

/// Las cartas Jeppesen (`/charts` del backend). **Son contenido pago** (invariante 11): las sirve el
/// backend sólo a quien tiene `jeppesen_access`. Sin acceso la lista es vacía y la sección no se
/// dibuja, como en la web. Las que se abren quedan guardadas en el teléfono para verlas sin señal, y
/// se borran si el backend deja de listarlas para esa cuenta.
struct CartaJeppesen: Decodable, Hashable, Identifiable {
    let categoria: String
    let archivo: String
    var id: String { categoria + "/" + archivo }
    /// "10-9 SAEZ Airport.pdf" → "10-9 SAEZ Airport".
    var titulo: String { archivo.hasSuffix(".pdf") ? String(archivo.dropLast(4)) : archivo }
}

extension Sesion {
    func cartasJeppesen(_ icao: String) async -> [CartaJeppesen] {
        let carpeta = Self.carpetaJeppesen(icao)
        guard let (d, code) = try? await enviar("GET", Config.api.appending(path: "charts/\(icao)")) else {
            // Sin red: las que ya estaban guardadas.
            return Self.guardadasJeppesen(icao)
        }
        guard code == 200, let lista = try? JSONDecoder().decode([CartaJeppesen].self, from: d) else {
            // Sin acceso (o ya no): lo guardado de esta cuenta para este aeródromo se borra.
            if code == 401 || code == 403 { try? FileManager.default.removeItem(at: carpeta) }
            return []
        }
        return lista
    }

    /// El PDF de una carta: el guardado si está, si no lo baja y lo guarda.
    func pdfJeppesen(_ icao: String, _ carta: CartaJeppesen) async throws -> URL {
        let destino = Self.carpetaJeppesen(icao).appending(path: carta.categoria).appending(path: carta.archivo)
        if FileManager.default.fileExists(atPath: destino.path) { return destino }
        let url = Config.api.appending(path: "charts").appending(path: icao).appending(path: carta.categoria).appending(path: carta.archivo)
        let d = try await pedir(url)
        try FileManager.default.createDirectory(at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
        try d.write(to: destino, options: [.atomic, .completeFileProtection])
        return destino
    }

    static func jeppesenGuardada(_ icao: String, _ carta: CartaJeppesen) -> Bool {
        FileManager.default.fileExists(atPath: carpetaJeppesen(icao).appending(path: carta.categoria).appending(path: carta.archivo).path)
    }

    /// Los aeródromos con alguna carta guardada en el teléfono, para llegar a ellas sin señal.
    static func aerodromosConJeppesen() -> [String] {
        let raiz = URL.applicationSupportDirectory.appending(path: "jeppesen")
        return ((try? FileManager.default.contentsOfDirectory(atPath: raiz.path)) ?? [])
            .filter { !guardadasJeppesen($0).isEmpty }
            .sorted()
    }

    static func carpetaJeppesen(_ icao: String) -> URL {
        URL.applicationSupportDirectory.appending(path: "jeppesen").appending(path: icao.filter(\.isLetter))
    }

    static func guardadasJeppesen(_ icao: String) -> [CartaJeppesen] {
        let raiz = carpetaJeppesen(icao)
        let fm = FileManager.default
        let categorias = (try? fm.contentsOfDirectory(atPath: raiz.path)) ?? []
        return categorias.flatMap { cat in
            ((try? fm.contentsOfDirectory(atPath: raiz.appending(path: cat).path)) ?? [])
                .filter { $0.hasSuffix(".pdf") }
                .map { CartaJeppesen(categoria: cat, archivo: $0) }
        }.sorted { ($0.categoria, $0.archivo) < ($1.categoria, $1.archivo) }
    }

    /// Al salir de la cuenta, las cartas pagas no quedan en el teléfono.
    static func borrarJeppesen() {
        try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: "jeppesen"))
    }
}
