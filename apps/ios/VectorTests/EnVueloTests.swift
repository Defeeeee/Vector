import XCTest
@testable import Vector

/// Lo mismo que contesta la web para cada caso (`casos-vuelo.json`, lo escribe
/// `apps/web/src/lib/datos-vuelo.test.ts` con `GENERAR_CASOS_IOS=1`).
final class EnVueloTests: XCTestCase {
    struct Casos: Decodable {
        struct Dep: Decodable { var tipo: String; var donde: String; var distintivo: String; var mhz: [String]; var nota: String? }
        struct CasoDep: Decodable { var lat: Double; var lon: Double; var altitudFt: Double?; var resultado: [Dep] }
        struct Lect: Decodable { var lat: Double; var lon: Double; var altitudFt: Double?; var gsKt: Double; var trackT: Double }
        struct Res: Decodable { var id: String; var distanciaNm: Double; var minutos: Double; var dependencia: Radio?; var condicionVertical: String? }
        struct CasoAviso: Decodable { var lectura: Lect; var resultado: Res? }
        struct CasoCerca: Decodable { var lat: Double; var lon: Double; var codigos: [String] }
        struct Hacia: Decodable { var distanciaNm: Double; var rumboT: Double; var eteMin: Double? }
        struct CasoProx: Decodable { var posicion: Punto; var actual: Int; var resultado: Int; var hacia: Hacia }
        struct Cambio: Decodable { var desdeNm: Double; var tipo: String; var distintivo: String; var mhz: [String] }
        struct Codigo: Decodable { var codigo: String; var lat: Double; var lon: Double }
        struct CasoCambio: Decodable { var puntos: [Codigo]; var altitudFt: Double; var desdeElAire: Bool; var resultado: [Cambio] }
        var dependencias: [CasoDep]
        var cambios: [CasoCambio]
        var avisos: [CasoAviso]
        var cercanos: [CasoCerca]
        var ruta: [Punto]
        var proximos: [CasoProx]
    }

    static func leer<T: Decodable>(_ nombre: String, en carpeta: String = "VectorTests") throws -> T {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(carpeta).appendingPathComponent(nombre)
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }

    var datos: DatosVuelo!
    var casos: Casos!

    override func setUpWithError() throws {
        datos = try Self.leer("datos-vuelo.json", en: "Vector/Recursos")
        casos = try Self.leer("casos-vuelo.json")
    }

    func testConQuienHablas() {
        for c in casos.dependencias {
            let r = EnVuelo.dependencias(Punto(lat: c.lat, lon: c.lon), c.altitudFt, datos)
            XCTAssertEqual(r.map(\.donde), c.resultado.map(\.donde), "\(c.lat),\(c.lon) a \(c.altitudFt.map { "\($0)" } ?? "?")")
            XCTAssertEqual(r.map(\.tipo.rawValue), c.resultado.map(\.tipo))
            XCTAssertEqual(r.map(\.distintivo), c.resultado.map(\.distintivo))
            XCTAssertEqual(r.map(\.mhz), c.resultado.map(\.mhz))
            XCTAssertEqual(r.map(\.nota), c.resultado.map(\.nota))
        }
    }

    func testConQuienHablasEnLaRuta() {
        XCTAssertFalse(casos.cambios.isEmpty)
        for c in casos.cambios {
            let p = c.puntos.map { PuntoRuta(codigo: $0.codigo, nombre: "", lat: $0.lat, lon: $0.lon) }
            let r = Frecuencias.deRuta(p, altitudFt: c.altitudFt, datos, desdeElAire: c.desdeElAire)
            let que = "\(p.map(\.codigo)) a \(c.altitudFt)"
            XCTAssertEqual(r.map(\.dependencia.distintivo), c.resultado.map(\.distintivo), que)
            XCTAssertEqual(r.map(\.dependencia.mhz), c.resultado.map(\.mhz), que)
            XCTAssertEqual(r.map(\.dependencia.tipo.rawValue), c.resultado.map(\.tipo), que)
            for (a, b) in zip(r, c.resultado) { XCTAssertEqual(a.desdeNm, b.desdeNm, accuracy: 1e-6) }
        }
    }

    func testFrases() {
        XCTAssertEqual(Frases.frecuencia("118.850"), "uno uno ocho decimal ocho cinco")
        XCTAssertEqual(Frases.frecuencia("119.00"), "uno uno nueve decimal cero")
        XCTAssertEqual(Frases.frecuencia("123.5 (ALTN)"), "uno dos tres decimal cinco")
        XCTAssertNil(Frases.frecuencia("5 kHz"))
        XCTAssertEqual(Frases.nombre("ATZ SAN FERNANDO (I)"), "A T Z San Fernando (I)")
        XCTAssertEqual(Frases.millas(0.4), "menos de una milla")
        let a = AvisoEspacio(espacioId: "x", nombre: "ATZ SAN FERNANDO", distanciaNm: 3.2, minutos: 2, entrada: Punto(lat: 0, lon: 0), dependencia: Radio(distintivo: "San Fernando Torre", mhz: ["119.00", "120.05"]))
        XCTAssertEqual(Frases.espacio(a), "En 3 millas entrás a la A T Z San Fernando. San Fernando Torre, uno uno nueve decimal cero.")
        XCTAssertEqual(Frases.proximo(PuntoRuta(codigo: "UGIMI", nombre: "Punto significativo", lat: 0, lon: 0), nm: 12.3, rumbo: 90), "Próximo punto, Ugimi. 12 millas, rumbo cero nueve cero.")
        // Una frecuencia que no se entiende no se dice; la clase G, sin número.
        XCTAssertNil(Frases.frecuenciaNueva(Dependencia(tipo: .torre, donde: "", distintivo: "X", mhz: [])))
        XCTAssertEqual(Frases.frecuenciaNueva(Dependencia(tipo: .claseG, donde: "", distintivo: "", mhz: [])), "Fuera de espacio controlado.")
    }

    func testAvisoDeEspacios() {
        for c in casos.avisos {
            let l = LecturaVuelo(lat: c.lectura.lat, lon: c.lectura.lon, altitudFt: c.lectura.altitudFt, gsKt: c.lectura.gsKt, trackT: c.lectura.trackT)
            let a = Aviso.calcular(l, datos)
            XCTAssertEqual(a?.espacioId, c.resultado?.id, "\(c.lectura)")
            guard let a, let r = c.resultado else { continue }
            XCTAssertEqual(a.distanciaNm, r.distanciaNm, accuracy: 1e-6)
            XCTAssertEqual(a.minutos, r.minutos, accuracy: 1e-6)
            XCTAssertEqual(a.condicionVertical, r.condicionVertical)
            XCTAssertEqual(a.dependencia, r.dependencia)
        }
    }

    func testAerodromosCercanos() {
        for c in casos.cercanos {
            XCTAssertEqual(Ruta.cercanos(Punto(lat: c.lat, lon: c.lon), datos.aerodromos).map(\.aerodromo.codigo), c.codigos)
        }
    }

    func testProximoPunto() {
        for c in casos.proximos {
            let i = Ruta.proximo(casos.ruta, c.posicion, c.actual)
            XCTAssertEqual(i, c.resultado)
            let h = Ruta.hacia(c.posicion, casos.ruta[i], 95)
            XCTAssertEqual(h.distanciaNm, c.hacia.distanciaNm, accuracy: 1e-9)
            XCTAssertEqual(h.rumboT, c.hacia.rumboT, accuracy: 1e-9)
            XCTAssertEqual(h.eteMin ?? -1, c.hacia.eteMin ?? -1, accuracy: 1e-9)
        }
    }

    func testRumboYPuntoDesdeSonRecíprocos() {
        let a = Punto(lat: -34.68, lon: -58.64), b = Punto(lat: -34.82, lon: -58.53)
        XCTAssertEqual((Nav.rumboVerdadero(a, b) + 180).truncatingRemainder(dividingBy: 360), Nav.rumboVerdadero(b, a), accuracy: 1e-9)
        let p = Nav.puntoDesde(a, 90, 10)
        XCTAssertEqual(p.lat, a.lat, accuracy: 1e-9)
        XCTAssertEqual(Nav.distanciaNm(a, p), 10, accuracy: 0.05)
    }
}
