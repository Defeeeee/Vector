import XCTest
@testable import Vector

/// El catálogo sin red y la ruta que se edita en el mapa: los casos de la web (`/api/puntos`,
/// `/api/aerovias` y `lib/ruta-en-vuelo.ts`) y las ediciones que sólo hace la app.
final class RutaEditableTests: XCTestCase {
    struct Casos: Decodable {
        struct P: Decodable { var codigo: String; var lat: Double; var lon: Double }
        struct CasoPunto: Decodable { var token: String; var resultado: P? }
        struct CasoVia: Decodable { var desde: String; var via: String; var hasta: String; var resultado: [String]? }
        struct CasoDirecto: Decodable { var tokens: [String]; var destino: String; var desde: Int; var resultado: [String] }
        struct CasoTras: Decodable { var posicion: Punto; var resultado: Int }
        var puntos: [CasoPunto]
        var vias: [CasoVia]
        var aqui: Punto
        var directos: [CasoDirecto]
        var trasCambio: [CasoTras]
        var ruta: [Punto]
    }

    var datos: DatosVuelo!
    var casos: Casos!
    var cat: Catalogo!

    override func setUpWithError() throws {
        datos = try EnVueloTests.leer("datos-vuelo.json", en: "Vector/Recursos")
        casos = try EnVueloTests.leer("casos-vuelo.json")
        cat = Catalogo(datos)
    }

    private func ruta(_ t: String...) -> RutaEditable { RutaEditable(paradas: t.map { .init(token: $0, puntos: [cat.punto($0)!]) }) }
    private var conVia: RutaEditable {
        RutaEditable(paradas: [.init(token: "UGIMI", puntos: [cat.punto("UGIMI")!]),
                               .init(token: "A306", puntos: cat.via("A306", desde: "UGIMI", hasta: "EZE")!, esVia: true),
                               .init(token: "EZE", puntos: [cat.punto("EZE")!])])
    }

    func testPuntosComoLaWeb() {
        for c in casos.puntos {
            let p = cat.punto(c.token)
            XCTAssertEqual(p?.codigo, c.resultado?.codigo, c.token)
            guard let p, let r = c.resultado else { continue }
            XCTAssertEqual(p.lat, r.lat, accuracy: 1e-6, c.token)
            XCTAssertEqual(p.lon, r.lon, accuracy: 1e-6, c.token)
        }
    }

    func testAeroviasComoLaWeb() {
        for c in casos.vias { XCTAssertEqual(cat.via(c.via, desde: c.desde, hasta: c.hasta)?.map(\.codigo), c.resultado, c.via) }
    }

    func testDirectoComoLaWeb() {
        for c in casos.directos {
            var r = RutaEditable(paradas: c.tokens.map { .init(token: $0, puntos: [cat.punto($0)!]) })
            r.directoA(cat.punto(c.destino)!, desde: casos.aqui, proximo: c.desde)
            XCTAssertEqual(r.paradas.map(\.token), c.resultado)
        }
    }

    func testProximoTrasCambioComoLaWeb() {
        for c in casos.trasCambio { XCTAssertEqual(RutaEditable.proximoTrasCambio(casos.ruta, c.posicion), c.resultado) }
    }

    func testInsertarMoverQuitar() {
        var r = ruta("SADF", "SAAK")
        r.insertar(cat.punto("SADM")!, despuesDe: 0)
        XCTAssertEqual(r.texto, "SADF SADM SAAK")
        r.mover(de: [2], a: 1)
        XCTAssertEqual(r.texto, "SADF SAAK SADM")
        r.reemplazar(1, por: cat.punto("GEZ")!)
        XCTAssertEqual(r.texto, "SADF GEZ SADM")
        r.quitar(1)
        XCTAssertEqual(r.texto, "SADF SADM")
        r.invertir()
        XCTAssertEqual(r.texto, "SADM SADF")
    }

    func testQuitarElDelMedioNoDejaDosIguales() {
        var r = ruta("SADF", "SADM", "SADF")
        r.quitar(1)
        XCTAssertEqual(r.texto, "SADF")
    }

    func testEditarAlLadoDeUnaAeroviaLaAbre() {
        var r = conVia
        XCTAssertEqual(r.puntos.map(\.codigo), ["UGIMI", "PTA", "EZE"])
        r.quitar(2)
        XCTAssertEqual(r.texto, "UGIMI PTA")
        r = conVia
        r.insertar(cat.punto("SADF")!, despuesDe: 1)
        XCTAssertEqual(r.texto, "UGIMI PTA SADF EZE")
        // Lejos de la aerovía, queda escrita.
        r = conVia
        r.agregarAlFinal(cat.punto("SADF")!)
        r.agregarAlFinal(cat.punto("SAAK")!)
        r.quitar(4)
        XCTAssertEqual(r.texto, "UGIMI A306 EZE SADF")
    }

    func testAgregarDondeMenosAlarga() {
        var r = ruta("SADF", "SAZM")
        r.agregarDondeConviene(cat.punto("EZE")!)
        XCTAssertEqual(r.texto, "SADF EZE SAZM")
        // En vuelo, lo ya pasado no se toca.
        r = ruta("SADF", "EZE", "SAZM")
        r.agregarDondeConviene(cat.punto("SADM")!, desde: 1)
        XCTAssertNotEqual(r.paradas[1].token, "SADM")
    }
}
