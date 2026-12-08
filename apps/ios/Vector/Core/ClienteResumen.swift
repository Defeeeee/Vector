import Foundation

/// El Resumen y Tu año en vuelo ya calculados por la web (`/api/app/resumen`, `lib/resumen-app.ts`):
/// los cinco períodos de una vez, así la app cambia de período sin volver a pedir.
struct Resumen: Decodable {
    struct Stats: Decodable { let totalHours: Double; let pic: Double; let imc: Double; let night: Double; let hood: Double; let landings: Int; let flights: Int }
    struct Fila: Decodable, Hashable { let label: String; let total: Double; let cells: [Double] }
    struct Extra: Decodable, Hashable { let label: String; let value: Double }
    struct Matriz: Decodable { let columns: [String]; let rows: [Fila]; let extras: [Extra]; let total: Double }
    struct Millas: Decodable { let totalNm: Double; let estimadasNm: Double; let masLargo: Double; let sinPosicion: Int }
    struct Aerodromo: Decodable, Hashable, Identifiable { let icao: String; let visits: Int; let nombre: String?; let lat: Double?; let lon: Double?; var id: String { icao } }
    struct Ruta: Decodable, Hashable { let origin: String; let destination: String; let times: Int; let hours: Double }
    struct Banda: Decodable, Hashable { let label: String; let range: String; let hours: Double }
    struct Horario: Decodable { let byHour: [Double]; let peakHour: Int?; let bands: [Banda] }
    struct AvionFila: Decodable, Hashable { let registration: String; let type: String; let flights: Int; let pic: Double; let total: Double }
    struct Idea: Decodable, Hashable { let eyebrow: String; let headline: String; let detail: String }
    struct Periodo: Decodable, Identifiable {
        let clave: String
        let etiqueta: String
        let stats: Stats
        let aperturaHoras: Double
        let matriz: Matriz
        let millas: Millas
        let aerodromos: [Aerodromo]
        let totalAerodromos: Int
        let rutas: [Ruta]
        let totalRutas: Int
        let horario: Horario
        let aviones: [AvionFila]
        let ideas: [Idea]
        var id: String { clave }
    }
    struct Racha: Decodable { let semanas: Int; let incluyeEstaSemana: Bool }
    struct EsteMes: Decodable { let horas: Double; let promedio: Double; let meses: Int; let diferencia: Double }
    struct Mes: Decodable, Hashable { let name: String; let hours: Double }
    struct Acumulado: Decodable, Hashable { let date: String; let total: Double; let monthHours: Double }
    struct Dia: Decodable, Hashable { let date: String; let hours: Double; let flights: Int }
    struct Heatmap: Decodable { let weeks: [[Dia?]]; let max: Double; let totalDays: Int; let totalHours: Double }

    let hoy: String
    let racha: Racha
    let esteMes: EsteMes
    let porMes: [Mes]
    let acumuladas: [Acumulado]
    let heatmap: Heatmap
    let periodos: [Periodo]
    let tuAno: TuAnoRespuesta?
}

struct TuAnoRespuesta: Decodable {
    let datos: TuAno
    let anios: [Int]
    let anioActual: Int
}

/// `lib/tu-ano.ts` (`TuAno`), tal cual.
struct TuAno: Decodable {
    struct Punto: Decodable, Hashable { let codigo: String; let nombre: String; let lat: Double; let lon: Double; let visitas: Int }
    struct Mapa: Decodable { let puntos: [Punto]; let tramos: [[Int]] }
    struct Base: Decodable { let codigo: String; let nombre: String; let visitas: Int }
    struct Largo: Decodable { let fecha: String; let ruta: String; let local: Bool; let horas: Double }
    struct MesTop: Decodable { let nombre: String; let horas: Double }
    struct Momento: Decodable { let nombre: String; let rango: String; let horas: Double }
    struct AvionTop: Decodable { let tipo: String; let horas: Double; let vuelos: Int; let matricula: String? }
    struct AvionAnio: Decodable, Hashable { let matricula: String; let tipo: String; let horas: Double; let vuelos: Int }
    struct Simulador: Decodable { let sesiones: Int; let horas: Double }
    struct Comparacion: Decodable { let anioAnterior: Int; let horasAnterior: Double; let porcentaje: Double }
    struct Hitos: Decodable { struct Ppa: Decodable { let fecha: String }; let horas: Double?; let ppa: Ppa? }

    let anio: Int
    let horas: Double
    let vuelos: Int
    let aterrizajes: Int
    let dias: Int
    let simulador: Simulador?
    let aerodromos: Int
    let base: Base?
    let mapa: Mapa
    let distanciaNm: Double
    let masLargo: Largo?
    let horasPorMes: [Double]
    let mesTop: MesTop?
    let momento: Momento?
    let avion: AvionTop?
    let aviones: [AvionAnio]
    let nocheHoras: Double
    let ifrHoras: Double
    let comparacion: Comparacion?
    let hitos: Hitos
}

extension Sesion {
    func resumen(anio: Int? = nil) async throws -> Resumen {
        var c = URLComponents(url: Config.web.appending(path: "api/app/resumen"), resolvingAgainstBaseURL: false)!
        if let anio { c.queryItems = [URLQueryItem(name: "anio", value: String(anio))] }
        return try Decodificar.json(Resumen.self, try await pedir(c.url!))
    }

    /// La imagen de Tu año (1080 × 1920, satori) que arma la web con los números de la sesión
    /// (invariante 10): sólo `anio` y `esquema` van en la URL.
    func imagenTuAno(anio: Int, esquema: String) async throws -> URL {
        var c = URLComponents(url: Config.web.appending(path: "api/tu-ano/imagen"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "anio", value: String(anio)), URLQueryItem(name: "esquema", value: esquema)]
        let data = try await pedir(c.url!)
        let url = FileManager.default.temporaryDirectory.appending(path: "Mi \(anio) en vuelo.png")
        try data.write(to: url, options: .atomic)
        return url
    }
}
