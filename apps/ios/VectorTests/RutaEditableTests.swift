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

    // MARK: el editor de burbujas (0.12)

    func testParadasYPuntos() {
        let r = conVia
        XCTAssertEqual(r.punto(deParada: 0), 0)
        XCTAssertEqual(r.punto(deParada: 2), r.puntos.count - 1)
        XCTAssertEqual(r.parada(dePunto: 1), 1)
        XCTAssertNil(r.punto(deParada: 9))
    }

    func testQuitarParada() {
        var r = conVia
        r.quitarParada(1)
        XCTAssertEqual(r.texto, "UGIMI EZE")
        // Sin su salida, la aerovía queda en puntos sueltos.
        var s = conVia
        let medios = s.paradas[1].puntos.map(\.codigo)
        s.quitarParada(2)
        XCTAssertEqual(s.paradas.map(\.token), ["UGIMI"] + medios)
        XCTAssertFalse(s.paradas.contains(where: \.esVia))
        var t = conVia
        t.quitarParada(0)
        XCTAssertEqual(t.paradas.map(\.token), medios + ["EZE"])
        var u = ruta("SADF", "SADM", "SADF")
        u.quitarParada(1)
        XCTAssertEqual(u.texto, "SADF")
    }

    func testCorrerParada() {
        var r = ruta("SADF", "SAAK", "SAAG")
        r.correrParada(0, 1)
        XCTAssertEqual(r.texto, "SAAK SADF SAAG")
        r.correrParada(2, 1)
        XCTAssertEqual(r.texto, "SAAK SADF SAAG")
        r.correrParada(2, -1)
        XCTAssertEqual(r.texto, "SAAK SAAG SADF")
        r.correrParada(2, -2)
        XCTAssertEqual(r.texto, "SADF SAAK SAAG")
    }

    func testEscribirEnSuLugar() {
        let r = ruta("SADF", "SAAG")
        XCTAssertEqual(r.texto(con: ["SAAK"], en: .alFinal), "SADF SAAG SAAK")
        XCTAssertEqual(r.texto(con: ["SAAK"], en: .antes(1)), "SADF SAAK SAAG")
        XCTAssertEqual(r.texto(con: ["UGIMI", "A306"], en: .despues(0)), "SADF UGIMI A306 SAAG")
        XCTAssertEqual(r.texto(con: ["SAAK"], en: .enLugarDe(1)), "SADF SAAK")
        XCTAssertEqual(r.texto(con: ["SAAG"], en: .alFinal), "SADF SAAG")
    }

    func testNavLogEnTierra() {
        let f = NavLog.filas([(nm: 10, minutos: 6), (nm: 20, minutos: 12)])
        XCTAssertEqual(f.map(\.acumuladoMin), [nil, 6, 18])
        XCTAssertEqual(NavLog.total(f).minutos, 18)
        // Un tramo sin tiempo: de ahí en más no se sabe, y el total tampoco.
        let g = NavLog.filas([(nm: 10, minutos: nil), (nm: 20, minutos: 12)])
        XCTAssertEqual(g.map(\.acumuladoMin), [nil, nil, nil])
        XCTAssertNil(NavLog.total(g).minutos)
        XCTAssertEqual(NavLog.total(g).nm, 30)
    }

    func testNavLogEnVuelo() {
        let t: [(nm: Double, minutos: Double?)] = [(10, 6), (20, 12), (30, nil)]
        let f = NavLog.filas(t, vuelo: .init(proximo: 2, alProximoNm: 5, gsKt: 60))
        XCTAssertEqual(f.map(\.estado), [.volado, .volado, .activo, .falta])
        XCTAssertEqual(f.map(\.acumuladoMin), [nil, nil, 5, 35])
        XCTAssertEqual(NavLog.total(f).nm, 35)
        // Yendo todavía al primer punto, y casi parado: distancia sí, tiempo no.
        let g = NavLog.filas(t, vuelo: .init(proximo: 0, alProximoNm: 7, gsKt: 5))
        XCTAssertEqual(g[0].estado, .activo)
        XCTAssertEqual(NavLog.total(g).nm, 67)
        XCTAssertNil(NavLog.total(g).minutos)
    }

    func testComponenteDeViento() {
        XCTAssertEqual(NavLog.componente(nm: 110, minutos: 60, tasKt: 100)!, 10, accuracy: 0.01)
        XCTAssertNil(NavLog.componente(nm: 0, minutos: 0, tasKt: 100))
    }

    func testPistasYSuViento() {
        let sadf = cat.lugares.first { $0.codigo == "SADF" }!
        XCTAssertEqual(sadf.pistas.map(\.nombre), ["5/23"])
        let v = sadf.pistas[0].conViento(de: 224, kt: 10)
        XCTAssertEqual(v.cabecera, "23")
        XCTAssertEqual(v.frente, 10, accuracy: 0.01)
        XCTAssertEqual(v.cruzado, 0, accuracy: 0.01)
        XCTAssertEqual(sadf.pistas[0].conViento(de: 44, kt: 10).cabecera, "05")
        XCTAssertEqual(cat.lugar(de: cat.punto("SADF")!)?.clase, .aerodromo)
        XCTAssertEqual(cat.lugar(de: cat.punto("FDO")!)?.codigo, "SADF")
    }
}

/// La hora de salida del plan (0.14).
final class HoraDeSalidaTests: XCTestCase {
    let ahora = Date(timeIntervalSince1970: 1_798_300_812)

    func testSinElegirEsEnMediaHoraRedondeada() {
        let h = HoraDeSalida.efectiva(nil, ahora: ahora)
        XCTAssertTrue(Int(h.timeIntervalSince1970) % 300 == 0)
        XCTAssertTrue((1800...2100).contains(h.timeIntervalSince(ahora)))
        // Un minuto después sigue siendo la misma: no se vuelve a pedir el pronóstico.
        XCTAssertTrue(HoraDeSalida.efectiva(nil, ahora: ahora.addingTimeInterval(30)) == h)
    }
    func testLaElegidaValeAunqueSeAtrase() {
        let e = ahora.addingTimeInterval(-10 * 60)
        XCTAssertTrue(HoraDeSalida.efectiva(e, ahora: ahora) == e)
        XCTAssertTrue(HoraDeSalida.efectiva(ahora.addingTimeInterval(-3600), ahora: ahora) > ahora)
    }
    func testNoSeCorreAlPasado() {
        XCTAssertTrue(HoraDeSalida.correr(ahora.addingTimeInterval(300), minutos: -15, ahora: ahora) == ahora)
    }
}
