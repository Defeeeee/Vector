import Foundation

/*
 Lo que la pantalla de vuelo calcula en el teléfono, sin red (plan 12, 0.5). Es el gemelo de:
 - `apps/web/src/lib/aviso-espacios.ts` (el aviso de "estás por entrar a…");
 - `dependenciasEn`, `firDe` y `alNorteDe` de `lib/firs.ts`, y `enVfr` de `lib/corredores-vfr.ts`
   ("con quién hablás");
 - `proximoPunto` y `haciaPunto` de `lib/mapa-ruta.ts` y `aerodromosMasCercanos` de
   `lib/ruta-en-vuelo.ts`;
 - `rumboVerdadero`, `puntoDesde` y `aMagnetico` de `lib/navegacion.ts`.

 **No interpreta texto del AIP**: los límites verticales, el ancho de cada corredor y las
 frecuencias llegan resueltos en `/api/app/datos-vuelo` (`lib/datos-vuelo.ts`). Los casos de
 `VectorTests/casos-vuelo.json` los escribe la web (`GENERAR_CASOS_IOS=1 npx vitest run
 src/lib/datos-vuelo.test.ts`) y `EnVueloTests` exige el mismo resultado.
 */

struct Punto: Codable, Equatable {
    var lat: Double
    var lon: Double
}

// MARK: - Los datos

struct Radio: Codable, Equatable {
    var distintivo: String
    var mhz: [String]
}

struct DatosVuelo: Codable {
    struct Aerodromo: Codable {
        var icao: String
        var local: String
        var nombre: String
        var lat: Double
        var lon: Double
        var controlado: Bool?
        var canal: [String]
        var torre: Radio?
        /// Desde la 0.11: la variación oeste (MADHEL) y el tamaño (L, M, S), para los rumbos y para dibujarlo.
        var variacionW: Double?
        var tamano: String = "S"
        /// Desde la 0.12, para dibujarlas.
        var pistas: [Pista] = []
        /// Desde la 0.15: la elevación, y el circuito sólo si el AIP o MADHEL publican algo (`Vuelo/Circuito.swift`).
        var elevacionFt: Double?
        var circuito: CircuitoPublicado?

        struct CircuitoPublicado: Codable, Equatable {
            /// "I", "D" o nil si publica algo que no se pudo leer.
            var lados: [String: String?]
            var alturaFt: Double?
            var alturaMaxFt: Double?
            var texto: String
            var fuente: String
        }

        /// `["05/23", rumbo verdadero de la primera cabecera, largo en pies]`. En las de MADHEL el rumbo sale
        /// del número: alcanza para el símbolo y para el viento a ojo.
        struct Pista: Codable, Equatable {
            var nombre: String, rumboT: Double, largoFt: Double?
            init(nombre: String, rumboT: Double, largoFt: Double?) { self.nombre = nombre; self.rumboT = rumboT; self.largoFt = largoFt }
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                nombre = try c.decode(String.self); rumboT = try c.decode(Double.self); largoFt = try c.decodeIfPresent(Double.self)
            }
            func encode(to encoder: Encoder) throws {
                var c = encoder.unkeyedContainer()
                try c.encode(nombre); try c.encode(rumboT); try c.encode(largoFt)
            }

            /// La cabecera que queda de frente al viento, y cuánto da de frente y de costado.
            func conViento(de: Double, kt: Double) -> (cabecera: String, frente: Double, cruzado: Double) {
                let a = (de - rumboT) * .pi / 180, partes = nombre.split(separator: "/").map(String.init)
                let primera = cos(a) >= 0
                let n = partes.count == 2 ? partes[primera ? 0 : 1] : nombre
                return (n.count == 1 ? "0" + n : n, abs(cos(a)) * kt, abs(sin(a)) * kt)
            }
        }

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            icao = try c.decode(String.self)
            local = try c.decode(String.self)
            nombre = try c.decode(String.self)
            lat = try c.decode(Double.self)
            lon = try c.decode(Double.self)
            controlado = try c.decodeIfPresent(Bool.self)
            canal = try c.decode([String].self)
            torre = try c.decodeIfPresent(Radio.self)
            // Un paquete de antes de la 0.11 termina acá.
            if !c.isAtEnd { variacionW = try c.decodeIfPresent(Double.self) }
            if !c.isAtEnd { tamano = try c.decode(String.self) }
            if !c.isAtEnd { pistas = try c.decode([Pista].self) }
            if !c.isAtEnd { elevacionFt = try c.decodeIfPresent(Double.self) }
            if !c.isAtEnd { circuito = try c.decodeIfPresent(CircuitoPublicado.self) }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(icao); try c.encode(local); try c.encode(nombre); try c.encode(lat); try c.encode(lon)
            try c.encode(controlado); try c.encode(canal); try c.encode(torre)
            try c.encode(variacionW); try c.encode(tamano); try c.encode(pistas)
            try c.encode(elevacionFt); try c.encode(circuito)
        }

        /// Lo que se escribe en la ruta: el OACI y, si no tiene, el designador local.
        var codigo: String { icao.isEmpty ? local : icao }
    }

    struct Espacio: Codable, Identifiable {
        var id: String
        var tipo: String
        var nombre: String
        var limites: String
        var pisoFt: Double?
        var techoFt: Double?
        var pisoAgl: Bool
        var poligono: [[Double]]
        var huecos: [[[Double]]]
        var dependencia: Radio?
    }

    struct Frecuencias: Codable {
        struct Sector: Codable { var nombre: String?; var mhz: [String] }
        var distintivo: String
        var sectores: [Sector]
    }

    struct Fir: Codable {
        var nombre: String
        var poligono: [[Double]]
        var bordes: [[[Double]]]
        var centro: Frecuencias?
        var lineaSectores: [[Double]]?
    }

    struct Regla: Codable { var mediaNm: Double; var techoFt: Double }

    struct Corredor: Codable {
        var nombre: String
        var eje: [[Double]]
        var agl: Bool
        var dentro: Regla
        var fuera: Regla
        var surDentroNm: Double?
        var informacion: String?
        /// La franja con su ancho, para dibujarla (0.11).
        var banda: [[Double]]?
    }

    struct SectorVfr: Codable {
        var nombre: String
        var poligono: [[Double]]
        var techoFt: Double
        var informacion: String?
    }

    struct Carta: Codable, Identifiable, Hashable {
        var id: String
        var nombre: String
        var zoomNativo: Int
        var zoomMinimo: Int
        /// [[sur, oeste], [norte, este]].
        var limites: [[Double]]
    }

    struct Cartas: Codable { var airac: String; var capas: [Carta] }

    /// La reserva final VFR de la RAAC 91.151(a), tal como la da la web.
    struct ReservaVfr: Codable { var diurnoMin: Double; var nocturnoMin: Double; var fuente: String }

    var esquema: Int
    var version: String
    var aerodromos: [Aerodromo]
    /// Desde la 0.6 (opcionales: un paquete anterior no los trae).
    var cartas: Cartas?
    var reservaVfr: ReservaVfr?
    var espacios: [Espacio]
    var firs: [Fir]
    var corredores: [Corredor]
    var sectores: [SectorVfr]
    /// Desde la 0.11 (`Vuelo/Catalogo.swift`): los puntos de una ruta que no son aeródromos.
    var radioayudas: [Radioayuda]?
    var fixes: [Fix]?
    var puntosVfr: [PuntoVfr]?
    var aerovias: [Aerovia]?
    var visuales: Visuales?
    /// De qué lado va el circuito donde nadie publica otra cosa (RAAC 91.128), desde la 0.15.
    struct CircuitoGeneral: Codable { var lado: String; var fuente: String }
    var circuitoGeneral: CircuitoGeneral?

    /// Sube sólo si cambia la forma (`ESQUEMA_DATOS_VUELO` de la web).
    static let esquemaConocido = 1
}

// MARK: - Navegación

enum Nav {
    static let radioNm = 3440.065

    /// Haversine, igual que `distanciaNmPrecisa`.
    static func distanciaNm(_ a: Punto, _ b: Punto) -> Double {
        Track.distanciaNm(a.lat, a.lon, b.lat, b.lon)
    }

    /// Rumbo verdadero loxodrómico (el que se puede volar), 0–360.
    static func rumboVerdadero(_ desde: Punto, _ hasta: Punto) -> Double {
        let f1 = desde.lat * .pi / 180, f2 = hasta.lat * .pi / 180
        let dPsi = log(tan(.pi / 4 + f2 / 2) / tan(.pi / 4 + f1 / 2))
        var dl = (hasta.lon - desde.lon) * .pi / 180
        if abs(dl) > .pi { dl -= (dl > 0 ? 1 : -1) * 2 * .pi }
        return (atan2(dl, dPsi) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// El punto a `nm` millas de `origen` con rumbo verdadero constante.
    static func puntoDesde(_ origen: Punto, _ rumboT: Double, _ nm: Double) -> Punto {
        let d = nm / radioNm
        let t = rumboT * .pi / 180
        let f1 = origen.lat * .pi / 180, l1 = origen.lon * .pi / 180
        let df = d * cos(t)
        let f2 = f1 + df
        let dPsi = log(tan(.pi / 4 + f2 / 2) / tan(.pi / 4 + f1 / 2))
        let q = abs(dPsi) > 1e-11 ? df / dPsi : cos(f1)
        let dl = d * sin(t) / q
        var lon = ((l1 + dl) * 180 / .pi + 540).truncatingRemainder(dividingBy: 360)
        if lon < 0 { lon += 360 }
        return Punto(lat: f2 * 180 / .pi, lon: lon - 180)
    }

    /// Variación oeste positiva.
    static func aMagnetico(_ verdadero: Double, _ variacionW: Double) -> Double {
        ((verdadero + variacionW).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Ray casting en lat/lon, como `contiene` de `espacios-aereos.ts`.
    static func contiene(_ poligono: [[Double]], _ p: Punto) -> Bool {
        var adentro = false
        var j = poligono.count - 1
        for i in 0..<poligono.count {
            let yi = poligono[i][0], xi = poligono[i][1], yj = poligono[j][0], xj = poligono[j][1]
            if (yi > p.lat) != (yj > p.lat) && p.lon < (xj - xi) * (p.lat - yi) / (yj - yi) + xi { adentro.toggle() }
            j = i
        }
        return adentro
    }

    /// Distancia (NM, plano local) de `p` al segmento `a → b`, y si `p` queda al norte de él.
    static func aSegmento(_ p: Punto, _ a: Punto, _ b: Punto) -> (d: Double, norte: Bool) {
        let k = cos(p.lat * .pi / 180) * 60
        let px = p.lon * k, py = p.lat * 60, ax = a.lon * k, ay = a.lat * 60, bx = b.lon * k, by = b.lat * 60
        let dx = bx - ax, dy = by - ay
        let t = (dx != 0 || dy != 0) ? max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy))) : 0
        let qx = ax + t * dx, qy = ay + t * dy
        return (hypot(px - qx, py - qy), py > qy)
    }

    static func punto(_ par: [Double]) -> Punto { Punto(lat: par[0], lon: par[1]) }

    static func distanciaAlBorde(_ anillo: [[Double]], _ p: Punto) -> Double {
        var m = Double.infinity
        for i in 0..<anillo.count {
            m = min(m, aSegmento(p, punto(anillo[i]), punto(anillo[(i + 1) % anillo.count])).d)
        }
        return m
    }
}

// MARK: - Con quién hablás

struct Dependencia: Equatable {
    enum Tipo: String { case torre, tma, claseG, centro, aerodromo }
    var tipo: Tipo
    var donde: String
    var distintivo: String
    var mhz: [String]
    var nota: String?
}

enum EnVuelo {
    /// Por encima de esto la FIR es clase A o F (ENR 2.1).
    static let techoClaseG = 24500.0

    static func dentro(_ e: DatosVuelo.Espacio, _ p: Punto) -> Bool {
        Nav.contiene(e.poligono, p) && !e.huecos.contains { Nav.contiene($0, p) }
    }

    static func miles(_ n: Double) -> String {
        let s = String(Int(n.rounded()))
        var out = ""
        for (i, ch) in s.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { out.append(".") }
            out.append(ch)
        }
        return String(out.reversed())
    }

    struct EnVfr { var esCorredor: Bool; var nombre: String; var techoFt: Double; var agl: Bool; var informacion: String? }

    /// `enVfr` de `corredores-vfr.ts`, con el ancho y el techo ya resueltos por la web.
    static func enVfr(_ p: Punto, _ altitudFt: Double?, _ datos: DatosVuelo) -> EnVfr? {
        for s in datos.sectores where Nav.contiene(s.poligono, p) && (altitudFt == nil || altitudFt! <= s.techoFt) {
            return EnVfr(esCorredor: false, nombre: s.nombre, techoFt: s.techoFt, agl: false, informacion: s.informacion)
        }
        let enCtr = datos.espacios.contains { $0.tipo == "CTR" && Nav.contiene($0.poligono, p) }
        for c in datos.corredores {
            let regla = enCtr ? c.dentro : c.fuera
            if !c.agl, let a = altitudFt, a > regla.techoFt { continue }
            for i in 1..<max(1, c.eje.count) {
                let r = Nav.aSegmento(p, Nav.punto(c.eje[i - 1]), Nav.punto(c.eje[i]))
                let media = (c.surDentroNm != nil && enCtr && !r.norte) ? c.surDentroNm! : regla.mediaNm
                if r.d <= media {
                    return EnVfr(esCorredor: true, nombre: c.nombre, techoFt: regla.techoFt, agl: c.agl, informacion: c.informacion)
                }
            }
        }
        return nil
    }

    /// La FIR de un punto, o la más cercana a menos de 10 NM (la costa del río Uruguay).
    static func firDe(_ p: Punto, _ firs: [DatosVuelo.Fir]) -> DatosVuelo.Fir? {
        if let f = firs.first(where: { Nav.contiene($0.poligono, p) }) { return f }
        var mejor: (DatosVuelo.Fir, Double)?
        for f in firs {
            for borde in f.bordes where borde.count > 1 {
                for i in 1..<borde.count {
                    let d = Nav.aSegmento(p, Nav.punto(borde[i - 1]), Nav.punto(borde[i])).d
                    if d < 10 && (mejor == nil || d < mejor!.1) { mejor = (f, d) }
                }
            }
        }
        return mejor?.0
    }

    static func alNorteDe(_ linea: [Punto], _ p: Punto) -> Bool {
        guard let primero = linea.first, let ultimo = linea.last else { return false }
        if p.lon <= primero.lon { return p.lat > primero.lat }
        if p.lon >= ultimo.lon { return p.lat > ultimo.lat }
        for i in 1..<linea.count {
            let a = linea[i - 1], b = linea[i]
            if p.lon >= min(a.lon, b.lon) && p.lon <= max(a.lon, b.lon) && a.lon != b.lon {
                return p.lat > a.lat + (p.lon - a.lon) / (b.lon - a.lon) * (b.lat - a.lat)
            }
        }
        return p.lat > primero.lat
    }

    /// Quién te atiende en un punto, del espacio más chico al más grande (`dependenciasEn`).
    static func dependencias(_ p: Punto, _ altitudFt: Double?, _ datos: DatosVuelo) -> [Dependencia] {
        var out: [Dependencia] = []
        let orden = ["ATZ": 0, "CTR": 1, "TMA": 2]
        let adentro = datos.espacios.enumerated()
            .filter { _, e in e.dependencia != nil && dentro(e, p) }
            .filter { _, e in
                guard let a = altitudFt, let piso = e.pisoFt, let techo = e.techoFt else { return true }
                return a <= techo && a >= piso
            }
            // Estable, como `Array.sort` de JS.
            .sorted { (orden[$0.1.tipo] ?? 9, $0.0) < (orden[$1.1.tipo] ?? 9, $1.0) }
            .map(\.1)
        let corredor = enVfr(p, altitudFt, datos)
        let atzControlada = adentro.contains { $0.tipo == "ATZ" }
        if let c = corredor, !atzControlada {
            var nota = "\(c.esCorredor ? "Corredor" : "Sector") VFR de ENR 3.3: hasta \(miles(c.techoFt)) ft\(c.agl ? " sobre el terreno" : "")."
            if let i = c.informacion { nota += " Información de vuelo: \(i)." }
            out.append(Dependencia(tipo: .claseG, donde: c.nombre, distintivo: "Sin control (clase G)", mhz: [], nota: nota))
        } else {
            for e in adentro {
                out.append(Dependencia(tipo: e.tipo == "TMA" ? .tma : .torre, donde: e.nombre,
                                       distintivo: e.dependencia!.distintivo, mhz: e.dependencia!.mhz))
            }
        }
        if let fir = firDe(p, datos.firs), let centro = fir.centro, let primero = centro.sectores.first {
            let conSectores = centro.sectores.filter { s in s.nombre == "NORTE" || s.nombre == "SUR" }
            var sector = primero
            if let linea = fir.lineaSectores, conSectores.count == 2 {
                let norte = alNorteDe(linea.map(Nav.punto), p)
                sector = conSectores.first { $0.nombre == (norte ? "NORTE" : "SUR") } ?? sector
            }
            let donde = fir.nombre + (sector.nombre.map { " · Sector \($0.lowercased())" } ?? "")
            if let a = altitudFt, a > techoClaseG {
                out.append(Dependencia(tipo: .centro, donde: donde, distintivo: centro.distintivo, mhz: sector.mhz))
            } else {
                out.append(Dependencia(tipo: .claseG, donde: "Clase G · \(donde)", distintivo: "Sin control (clase G)", mhz: [],
                                       nota: "Información de vuelo: \(centro.distintivo) \(sector.mhz.joined(separator: " · "))"))
            }
        }
        return out
    }
}

// MARK: - El aviso de espacios

struct LecturaVuelo {
    var lat: Double
    var lon: Double
    var altitudFt: Double?
    var gsKt: Double?
    var trackT: Double?
    var punto: Punto { Punto(lat: lat, lon: lon) }
}

struct AvisoEspacio: Equatable {
    var espacioId: String
    var nombre: String
    var distanciaNm: Double
    var minutos: Double
    var entrada: Punto
    var dependencia: Radio?
    var condicionVertical: String?
}

enum Aviso {
    static let gsMinimaKt = 15.0
    static let horizonteMin = 3.0
    static let horizonteMinNm = 5.0
    static let pasoNm = 0.25
    static let margenVerticalFt = 500.0
    static let sostenerS = 20.0
    static let alejarseNm = 1.0

    /// `chequeoVertical`: sólo se descarta si queda claramente por arriba del techo o por debajo del piso.
    static func chequeoVertical(_ e: DatosVuelo.Espacio, _ altitudFt: Double?) -> (descartar: Bool, condicion: String?) {
        guard let piso = e.pisoFt, let techo = e.techoFt else { return (false, "límites verticales sin confirmar") }
        let pisoUtil = piso > 0 && !e.pisoAgl
        let techoTxt: String? = techo >= 999999 ? nil : "\(EnVuelo.miles(techo)) ft"
        guard let a = altitudFt else { return (false, techoTxt.map { "si estás por debajo de \($0)" }) }
        if techoTxt != nil && a > techo + margenVerticalFt { return (true, nil) }
        if pisoUtil && a < piso - margenVerticalFt { return (true, nil) }
        if let t = techoTxt, a > techo { return (false, "si estás por debajo de \(t)") }
        if pisoUtil && a < piso { return (false, "si estás por arriba de \(EnVuelo.miles(piso)) ft") }
        return (false, nil)
    }

    private static func bordeEntre(_ e: DatosVuelo.Espacio, _ origen: Punto, _ trackT: Double, _ dA: Double, _ dB: Double) -> (p: Punto, nm: Double) {
        var lo = dA, hi = dB
        var adentro = Nav.puntoDesde(origen, trackT, dB)
        for _ in 0..<5 {
            let mid = (lo + hi) / 2
            let p = Nav.puntoDesde(origen, trackT, mid)
            if EnVuelo.dentro(e, p) { hi = mid; adentro = p } else { lo = mid }
        }
        return (adentro, hi)
    }

    /// El primer espacio en el que todavía no estás y al que entrarías si seguís derecho.
    static func calcular(_ l: LecturaVuelo, _ datos: DatosVuelo) -> AvisoEspacio? {
        guard let gs = l.gsKt, gs >= gsMinimaKt, let trk = l.trackT, !trk.isNaN else { return nil }
        let p0 = l.punto
        let horizonte = max(gs * horizonteMin / 60, horizonteMinNm)
        let adentro = Set(datos.espacios.filter { EnVuelo.dentro($0, p0) }.map(\.id))
        let candidatos = datos.espacios.filter { !adentro.contains($0.id) && $0.poligono.count >= 3 }
        var pendientes = Set(candidatos.map(\.id))
        var hallados: [(e: DatosVuelo.Espacio, nm: Double, p: Punto)] = []
        var dPrevio = 0.0
        let pasos = Int((horizonte / pasoNm).rounded(.up))
        var k = 1
        while k <= pasos && !pendientes.isEmpty {
            let d = min(horizonte, Double(k) * pasoNm)
            let p = Nav.puntoDesde(p0, trk, d)
            for e in candidatos where pendientes.contains(e.id) && EnVuelo.dentro(e, p) {
                pendientes.remove(e.id)
                let b = bordeEntre(e, p0, trk, dPrevio, d)
                hallados.append((e, b.nm, b.p))
            }
            dPrevio = d
            k += 1
        }
        // Estable, como JS.
        let ordenados = hallados.enumerated().sorted { ($0.1.nm, $0.0) < ($1.1.nm, $1.0) }.map(\.1)
        for h in ordenados {
            let v = chequeoVertical(h.e, l.altitudFt)
            if v.descartar { continue }
            return AvisoEspacio(espacioId: h.e.id, nombre: h.e.nombre, distanciaNm: h.nm, minutos: h.nm / gs * 60, entrada: h.p,
                                dependencia: dependenciaDe(h.e, h.p, l.altitudFt, datos), condicionVertical: v.condicion)
        }
        return nil
    }

    private static func dependenciaDe(_ e: DatosVuelo.Espacio, _ entrada: Punto, _ altitudFt: Double?, _ datos: DatosVuelo) -> Radio? {
        if let d = EnVuelo.dependencias(entrada, altitudFt, datos).first(where: { ($0.tipo == .torre || $0.tipo == .tma) && $0.donde == e.nombre }) {
            return Radio(distintivo: d.distintivo, mhz: d.mhz)
        }
        return e.dependencia
    }

    struct Estado: Equatable {
        var aviso: AvisoEspacio
        var confirmadoEn: Date
        var distanciaConfirmadaNm: Double
    }

    /// La histéresis (`sostenerAviso`): un GPS que tiembla en el rumbo no lo prende y lo apaga.
    static func sostener(_ previo: Estado?, _ nuevo: AvisoEspacio?, _ l: LecturaVuelo, _ ahora: Date, _ datos: DatosVuelo) -> Estado? {
        if let n = nuevo { return Estado(aviso: n, confirmadoEn: ahora, distanciaConfirmadaNm: n.distanciaNm) }
        guard let previo, let e = datos.espacios.first(where: { $0.id == previo.aviso.espacioId }) else { return nil }
        if EnVuelo.dentro(e, l.punto) { return nil }
        if let gs = l.gsKt, gs < gsMinimaKt { return nil }
        if ahora.timeIntervalSince(previo.confirmadoEn) > sostenerS { return nil }
        let borde = Nav.distanciaAlBorde(e.poligono, l.punto)
        if borde > previo.distanciaConfirmadaNm + alejarseNm { return nil }
        var s = previo
        s.aviso.distanciaNm = borde
        if let gs = l.gsKt, gs >= gsMinimaKt { s.aviso.minutos = borde / gs * 60 }
        return s
    }

    /// "En 2,3 NM (1 min) entrás a la CTR EZEIZA · Torre 118.850" (`textoDelAviso`).
    static func texto(_ a: AvisoEspacio) -> String {
        let base = "En \(nmCorto(a.distanciaNm)) NM (\(minutosCorto(a.minutos))) entrás a la \(a.nombre)"
        let radio = a.dependencia.map { " · \($0.distintivo)" + ($0.mhz.isEmpty ? "" : " \($0.mhz.joined(separator: " · "))") } ?? ""
        return base + radio + (a.condicionVertical.map { " (\($0))" } ?? "")
    }

    static func nmCorto(_ nm: Double) -> String { String(format: "%.1f", nm).replacingOccurrences(of: ".", with: ",") }

    static func minutosCorto(_ min: Double) -> String {
        min < 0.5 ? "menos de 1 min" : "\(max(1, Int(min.rounded()))) min"
    }
}

// MARK: - La ruta en vuelo

struct PuntoRuta: Codable, Equatable, Identifiable {
    var codigo: String
    var nombre: String
    var lat: Double
    var lon: Double
    var id: String { "\(codigo)-\(lat)-\(lon)" }
    var punto: Punto { Punto(lat: lat, lon: lon) }
}

enum Ruta {
    static let llegadaNm = 1.0

    /// `proximoPunto`: avanza al llegar o al pasar la perpendicular; nunca vuelve atrás.
    static func proximo(_ puntos: [Punto], _ posicion: Punto, _ actual: Int) -> Int {
        guard !puntos.isEmpty else { return 0 }
        var i = max(0, min(actual, puntos.count - 1))
        while i < puntos.count - 1 {
            let p = puntos[i]
            if Nav.distanciaNm(posicion, p) < llegadaNm { i += 1 }
            else if i == 0 ? Nav.distanciaNm(posicion, puntos[1]) < Nav.distanciaNm(p, puntos[1]) : pasoDeLargo(puntos[i - 1], p, posicion) { i += 1 }
            else { break }
        }
        return i
    }

    private static func pasoDeLargo(_ a: Punto, _ b: Punto, _ posicion: Punto) -> Bool {
        let tramo = Nav.rumboVerdadero(a, b)
        let desdeB = Nav.rumboVerdadero(b, posicion)
        let dif = abs((desdeB - tramo + 540).truncatingRemainder(dividingBy: 360) - 180)
        return dif < 90
    }

    struct Hacia: Equatable { var distanciaNm: Double; var rumboT: Double; var eteMin: Double? }

    static func hacia(_ posicion: Punto, _ punto: Punto, _ gsKt: Double?) -> Hacia {
        let d = Nav.distanciaNm(posicion, punto)
        return Hacia(distanciaNm: d, rumboT: Nav.rumboVerdadero(posicion, punto), eteMin: (gsKt ?? 0) > 20 ? d / gsKt! * 60 : nil)
    }

    /// Lo que falta hasta el final, por la ruta.
    static func alDestino(_ p: Punto, _ puntos: [Punto], _ proximo: Int) -> Double? {
        guard puntos.indices.contains(proximo) else { return nil }
        return zip(puntos[proximo...], puntos[proximo...].dropFirst()).reduce(Nav.distanciaNm(p, puntos[proximo])) { $0 + Nav.distanciaNm($1.0, $1.1) }
    }

    /// El punto de la ruta a `nm` de acá.
    static func punto(a nm: Double, desde p: Punto, _ puntos: [Punto], _ proximo: Int) -> Punto? {
        guard nm >= 0, puntos.indices.contains(proximo) else { return nil }
        var a = p, falta = nm
        for b in puntos[proximo...] {
            let d = Nav.distanciaNm(a, b)
            if falta <= d { return Nav.puntoDesde(a, Nav.rumboVerdadero(a, b), falta) }
            falta -= d; a = b
        }
        return nil
    }

    struct Cercano: Identifiable { var aerodromo: DatosVuelo.Aerodromo; var distanciaNm: Double; var rumboT: Double; var id: String { aerodromo.codigo } }

    /// Los `n` aeródromos más cercanos, del más cerca al más lejos.
    static func cercanos(_ p: Punto, _ aerodromos: [DatosVuelo.Aerodromo], _ n: Int = 6) -> [Cercano] {
        aerodromos.compactMap { a -> Cercano? in
            guard !a.codigo.isEmpty, a.lat.isFinite, a.lon.isFinite else { return nil }
            let q = Punto(lat: a.lat, lon: a.lon)
            return Cercano(aerodromo: a, distanciaNm: Nav.distanciaNm(p, q), rumboT: Nav.rumboVerdadero(p, q))
        }
        .sorted { $0.distanciaNm != $1.distanciaNm ? $0.distanciaNm < $1.distanciaNm : $0.aerodromo.codigo < $1.aerodromo.codigo }
        .prefix(max(0, n)).map { $0 }
    }

    /// "1 h 05 min", "12 min".
    static func duracionCorta(_ minutos: Double) -> String {
        let total = Int(minutos.rounded())
        let h = total / 60, m = total % 60
        return h > 0 ? "\(h) h \(String(format: "%02d", m)) min" : "\(m) min"
    }
}
