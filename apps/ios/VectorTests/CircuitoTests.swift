import XCTest
@testable import Vector

/// El circuito, el descenso, el planeo y el repaso (0.15).
final class CircuitoTests: XCTestCase {
    private func aerodromo(_ json: String) throws -> DatosVuelo.Aerodromo { try JSONDecoder().decode(DatosVuelo.Aerodromo.self, from: Data(json.utf8)) }
    private let general = DatosVuelo.CircuitoGeneral(lado: "I", fuente: "RAAC 91.128(a)(3)")
    private let base = #"["","AAA","Prueba",-34.5,-58.6,false,[],null,9,"S",[["5/23",50,3000]]"#

    func testLado() throws {
        let sin = try aerodromo(base + ",60,null]")
        let c = try XCTUnwrap(Circuito.de(sin, cabecera: "23", general: general, alturaHabitual: 1000))
        XCTAssertEqual(c.lado, .izquierda); XCTAssertNil(c.texto); XCTAssertFalse(c.alturaPublicada)
        XCTAssertEqual(c.altitudFt, 1050); XCTAssertEqual(c.inicialT, 50); XCTAssertEqual(c.basicaT, 320)
        let pub = try aerodromo(base + #",60,{"lados":{"05":"D","23":null},"alturaFt":null,"alturaMaxFt":650,"texto":"x","fuente":"MADHEL"}]"#)
        XCTAssertEqual(Circuito.de(pub, cabecera: "05", general: general, alturaHabitual: 1000)?.lado, .derecha)
        // El tope publicado le gana a la altura habitual.
        XCTAssertEqual(Circuito.de(pub, cabecera: "05", general: general, alturaHabitual: 1000)?.alturaAglFt, 650)
        // Publica algo que no se entendió: ni lado ni dibujo, y no "izquierda".
        let no = try XCTUnwrap(Circuito.de(pub, cabecera: "23", general: general, alturaHabitual: 1000))
        XCTAssertNil(no.lado); XCTAssertTrue(no.piernas(pub).isEmpty)
        // Un paquete de antes de la 0.15.
        XCTAssertNil(try aerodromo(base + "]").elevacionFt)
    }

    func testDibujo() throws {
        let a = try aerodromo(base + ",60,null]")
        let p = Circuito.de(a, cabecera: "05", general: general, alturaHabitual: 1000)!.piernas(a)
        XCTAssertEqual(p.map(\.nombre), ["Inicial", "Básica", "Final"])
        for (x, y) in zip(p, p.dropFirst()) { XCTAssertLessThan(Nav.distanciaNm(x.hasta, y.desde), 0.01) }
        for x in p { XCTAssertEqual(cos((Nav.rumboVerdadero(x.desde, x.hasta) - x.rumboT) * .pi / 180), 1, accuracy: 0.001) }
        // Por izquierda de la 05, el circuito queda al noroeste.
        XCTAssertGreaterThan(p[0].desde.lat, a.lat); XCTAssertEqual(p[2].rumboT, 50)
    }

    func testCabeceraPorViento() throws {
        let a = try aerodromo(#"["","AAA","",-34,-58,false,[],null,9,"S",[["01/19",10,3000],["10/28",100,5000]],0,null]"#)
        XCTAssertEqual(Circuito.porViento(a, de: 280, kt: 12)?.cabecera, "28")
        XCTAssertEqual(Circuito.porViento(a, de: 200, kt: 12)?.cabecera, "19")
        XCTAssertNil(Circuito.porViento(a, de: 200, kt: 2)); XCTAssertNil(Circuito.porViento(a, de: nil, kt: 12))
        // Igual para las dos: la más larga.
        XCTAssertEqual(Circuito.porViento(a, de: 55, kt: 12)?.cabecera, "10")
    }

    func testDescenso() throws {
        // 2.000 ft a 500 ft/min son 4 min: 6 NM a 90 kt, más las 3 de antes.
        let g = try XCTUnwrap(Descenso.calcular(altitudFt: 3000, objetivoFt: 1000, alDestinoNm: 12, gsKt: 90, fpm: 500))
        XCTAssertEqual(g.faltaNm, 3, accuracy: 0.001); XCTAssertEqual(g.faltaMin, 2, accuracy: 0.001)
        XCTAssertEqual(Descenso.texto(g, en: "SADM", vario: 0), "Empezá a bajar en 2 min (3,0 NM), a 1.000 ft para SADM.")
        let tarde = try XCTUnwrap(Descenso.calcular(altitudFt: 3000, objetivoFt: 1000, alDestinoNm: 6, gsKt: 90, fpm: 500))
        XCTAssertEqual(tarde.fpmNecesario, 1000, accuracy: 0.1); XCTAssertLessThan(tarde.faltaNm, 0)
        XCTAssertNil(Descenso.calcular(altitudFt: 1200, objetivoFt: 1000, alDestinoNm: 6, gsKt: 90, fpm: 500))
        XCTAssertNil(Descenso.calcular(altitudFt: nil, objetivoFt: 1000, alDestinoNm: 6, gsKt: 90, fpm: 500))
        XCTAssertNil(Descenso.calcular(altitudFt: 3000, objetivoFt: nil, alDestinoNm: 6, gsKt: 90, fpm: 500))
    }

    func testPlaneo() {
        let p = Punto(lat: -34, lon: -58), a = Planeo.Avion(relacion: 9, velocidadKt: 65)
        // Sin viento, 6.076 ft son 9 NM.
        let r = Planeo.rayo(p, 6076.12, 90, a, nil)
        XCTAssertEqual(r.last!.nm, 9, accuracy: 0.25)
        let contra = Planeo.rayo(p, 6076.12, 90, a, Viento(direccion: 90, velocidad: 20)).last!.nm
        let cola = Planeo.rayo(p, 6076.12, 270, a, Viento(direccion: 90, velocidad: 20)).last!.nm
        XCTAssertEqual(contra, 9 * 45 / 65, accuracy: 0.25); XCTAssertEqual(cola, 9 * 85 / 65, accuracy: 0.25)
        XCTAssertTrue(Planeo.rayo(p, 3000, 90, .init(), nil).isEmpty)
        // El terreno lo corta; sin dato, se corta y se dice.
        let llano = Planeo.alcance(p, [r], [r.map { _ in 0 }]), loma = Planeo.alcance(p, [r], [r.map { $0.nm > 3 ? 5000 : 0 }]), nose = Planeo.alcance(p, [r], [r.map { $0.nm > 3 ? nil : 0 }])
        XCTAssertTrue(llano.completo); XCTAssertEqual(Nav.distanciaNm(p, llano.borde[0]), 8.8, accuracy: 0.25)
        XCTAssertLessThan(Nav.distanciaNm(p, loma.borde[0]), 3.1); XCTAssertTrue(loma.completo)
        XCTAssertFalse(nose.completo)
        let corto = Planeo.rayo(p, 3000, 90, a, nil, hastaNm: 2)
        guard case .con(let h) = Planeo.llegada(corto, corto.map { _ in 0 }, elevacionFt: 100) else { return XCTFail() }
        XCTAssertEqual(h, 3000 - 2 * 6076.12 / 9 - 100, accuracy: 1)
        XCTAssertEqual(Planeo.llegada(corto, corto.map { _ in nil }, elevacionFt: 100), .nose)
        XCTAssertEqual(Planeo.llegada(corto, corto.map { _ in 0 }, elevacionFt: 2900), .no)
        XCTAssertEqual(Planeo.llegada(corto, corto.map { $0.nm < 1.5 ? 2900 : 0 }, elevacionFt: 100), .no)
    }

    func testRepaso() {
        // Al este a 90 kt: 1,5 NM por minuto, con un desvío al norte en el medio.
        let p = Punto(lat: -34, lon: -58), b = Nav.puntoDesde(p, 90, 15), c = Nav.puntoDesde(p, 90, 30)
        var t: [PuntoTrack] = (0..<4).map { .init(t: Double($0) * 10_000, lat: p.lat, lon: p.lon, altFt: 50, gsKt: 5) }
        for i in 0...120 {
            let q = Nav.puntoDesde(Nav.puntoDesde(p, 90, Double(i) * 0.25), 0, i > 70 && i < 90 ? 2 : 0)
            t.append(.init(t: 40_000 + Double(i) * 10_000, lat: q.lat, lon: q.lon, altFt: 2500, gsKt: 90))
        }
        for i in 1...6 { t.append(.init(t: 1_240_000 + Double(i) * 10_000, lat: c.lat, lon: c.lon, altFt: 60, gsKt: 10)) }
        let plan = PlanVolado(puntos: [p, b, c].enumerated().map { PuntoRuta(codigo: "P\($0)", nombre: "", lat: $1.lat, lon: $1.lon) }, minutos: [9, nil], altitudFt: 2500)
        let r = Repaso.tramos(t, plan)
        XCTAssertEqual(r[0].realMin!, 10, accuracy: 0.2); XCTAssertEqual(r[0].planMin, 9)
        XCTAssertEqual(r[1].realMin!, 10, accuracy: 0.4); XCTAssertNil(r[1].planMin)
        XCTAssertEqual(Repaso.desvioMaximo(t, plan.puntos.map(\.punto))!.nm, 2, accuracy: 0.05)
        XCTAssertEqual(Repaso.crucero(t), 2500); XCTAssertEqual(Repaso.enElAireMin(t)!, 20, accuracy: 0.5)
        // Un punto por el que no pasó: ni ese tramo ni el que sale de él tienen tiempo.
        XCTAssertNil(Repaso.pasos(t, [p, Nav.puntoDesde(b, 0, 20), c])[1])
        XCTAssertEqual(Repaso.ralear(t, 20).count, 20); XCTAssertEqual(Repaso.ralear(t, 20).last, t.last)
        XCTAssertEqual(Ruta.alDestino(p, [p, b, c], 1)!, 30, accuracy: 0.05)
        XCTAssertLessThan(Nav.distanciaNm(Ruta.punto(a: 20, desde: p, [p, b, c], 1)!, Nav.puntoDesde(p, 90, 20)), 0.05)
    }
}
