import XCTest
@testable import Vector

/// Los mismos casos que `apps/web/src/lib/track-vuelo.test.ts`.
final class TrackTests: XCTestCase {
    private func l(_ lat: Double, _ lon: Double, precision: Double = 10) -> Lectura {
        Lectura(lat: lat, lon: lon, altitudFt: 1000, gsKt: 90, precisionM: precision)
    }

    func testRalea() {
        var p = Track.sumarPunto([], l(-34.45, -58.59), 0)
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(Track.sumarPunto(p, l(-34.46, -58.59), 2_000), p) // muy pronto
        XCTAssertEqual(Track.sumarPunto(p, l(-34.45, -58.59), 10_000), p) // quieto
        XCTAssertEqual(Track.sumarPunto(p, l(-34.45, -58.59), 61_000).count, 2) // quieto, pasó un minuto
        p = Track.sumarPunto(p, l(-34.46, -58.59), 5_000)
        XCTAssertEqual(p.count, 2)
    }

    func testRelojParaAtras() {
        let p = Track.sumarPunto([], l(-34.45, -58.59), 100_000)
        XCTAssertEqual(Track.sumarPunto(p, l(-34.46, -58.59), 50_000).count, 2)
    }

    func testDescartaMuchoError() {
        XCTAssertEqual(Track.sumarPunto([], l(-34.45, -58.59, precision: 400), 0), [])
    }

    func testResumen() {
        let p = [
            PuntoTrack(t: 0, lat: -34.0, lon: -58.0, altFt: 500, gsKt: 0),
            PuntoTrack(t: 60_000, lat: -34.5, lon: -58.0, altFt: 3500, gsKt: 100),
            PuntoTrack(t: 120_000, lat: -35.0, lon: -58.0, altFt: nil, gsKt: 100),
        ]
        let r = Track.resumen(p)
        XCTAssertEqual(r.distanciaNm, 60, accuracy: 0.5) // un grado de latitud ≈ 60 NM
        XCTAssertEqual(r.minutos, 2)
        XCTAssertEqual(r.altitudMaxFt, 3500)
    }

    func testSigueElTrack() {
        let t = TrackVuelo(inicio: 0, puntos: [PuntoTrack(t: 1_000_000, lat: -34, lon: -58, altFt: nil, gsKt: nil)], ruta: "", terminado: nil)
        XCTAssertTrue(Track.sigue(t, ahora: 1_000_000 + 29 * 60_000))
        XCTAssertFalse(Track.sigue(t, ahora: 1_000_000 + 31 * 60_000))
        XCTAssertFalse(Track.sigue(nil, ahora: 0))
    }

    func testLeeElFormatoDeLaWeb() throws {
        XCTAssertNil(Track.leer(Data("{".utf8)))
        let t = try XCTUnwrap(Track.leer(Data(#"{"inicio":1,"puntos":[[1,2,3,null,null]],"ruta":"SADF SADM","terminado":null}"#.utf8)))
        XCTAssertEqual(t.puntos, [PuntoTrack(t: 1, lat: 2, lon: 3, altFt: nil, gsKt: nil)])
        XCTAssertEqual(t.ruta, "SADF SADM")
        let vuelta = try XCTUnwrap(Track.leer(try JSONEncoder().encode(t)))
        XCTAssertEqual(vuelta, t)
    }

    func testGpx() {
        let inicio = 1_794_276_000_000.0 // 2026-11-10 02:00 UTC
        let t = TrackVuelo(inicio: inicio, puntos: [PuntoTrack(t: inicio, lat: -34.5, lon: -58.6, altFt: 3281, gsKt: 95)], ruta: "SADF SADM", terminado: nil)
        XCTAssertTrue(Track.gpx(t).contains(#"<trkpt lat="-34.500000" lon="-58.600000"><ele>1000.0</ele><time>2026-11-10T02:00:00.000Z</time></trkpt>"#))
        // A las 23 h del 9 en la Argentina: el archivo lleva la fecha argentina.
        XCTAssertEqual(Track.nombreDelGpx(t), "vuelo-2026-11-09-SADF-SADM.gpx")
    }

    // Un punto cada 5 s con la GS dada.
    private func serie(_ gss: [Double]) -> [PuntoTrack] {
        gss.enumerated().map { PuntoTrack(t: Double($0.offset) * 5000, lat: -34.5, lon: -58.6, altFt: 100, gsKt: $0.element) }
    }

    func testUnVuelo() {
        let m = Track.movimientos(serie([5, 12, 15, 60, 70, 80, 90, 90, 90, 70, 30, 20, 15, 8, 4]))
        XCTAssertEqual(m.despegues, [15_000])
        XCTAssertEqual(m.aterrizajes, [50_000])
        XCTAssertEqual(m.enTierraDesde, 50_000)
        XCTAssertTrue(m.quieto)
    }

    func testToqueYDespegue() {
        let m = Track.movimientos(serie([5, 60, 70, 80, 90, 30, 30, 30, 30, 70, 80, 90, 90]))
        XCTAssertEqual(m.aterrizajes.count, 1)
        XCTAssertEqual(m.despegues.count, 2)
        XCTAssertNil(m.enTierraDesde)
    }

    func testRuidoNoDespega() {
        XCTAssertEqual(Track.movimientos(serie([5, 5, 80, 5, 5, 5])).despegues, [])
    }
}
