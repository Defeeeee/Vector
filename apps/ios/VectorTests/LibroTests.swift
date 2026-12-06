import XCTest
@testable import Vector

/// `Libro` es gemelo de `calculateFlightDuration` (`lib/utils.ts`) y de `aUtc`, `normalizarHoraTipeada`
/// y `horariosDelVuelo` (`lib/horarios.ts`). Estos valores salen de esas funciones.
final class LibroTests: XCTestCase {
    func testDuracionEnDecimas() {
        XCTAssertEqual(Libro.duracion("14:05", "15:30"), 1.4)
        XCTAssertEqual(Libro.duracion("10:00", "10:02"), 0.0)
        XCTAssertEqual(Libro.duracion("10:00", "10:03"), 0.1)
        XCTAssertEqual(Libro.duracion("10:00", "10:33"), 0.5)
        XCTAssertEqual(Libro.duracion("10:00", "10:58"), 1.0)
        XCTAssertEqual(Libro.duracion("23:30", "00:45"), 1.3)
    }

    func testHoras() {
        XCTAssertEqual(Libro.aUtc("22:30"), "01:30")
        XCTAssertEqual(Libro.aLocal("01:30"), "22:30")
        XCTAssertEqual(Libro.normalizarHora("905"), "09:05")
        XCTAssertEqual(Libro.normalizarHora("1405"), "14:05")
        XCTAssertEqual(Libro.normalizarHora("9:05"), "09:05")
        let h = Libro.horarios(fecha: "2026-12-06", salidaUtc: "23:30", llegadaUtc: "00:40")
        XCTAssertEqual(h?.takeoff, "2026-12-06T23:30:00Z")
        XCTAssertEqual(h?.landing, "2026-12-07T00:40:00Z")
        XCTAssertEqual(Libro.hoy(ISO8601DateFormatter().date(from: "2026-12-07T02:00:00Z")!), "2026-12-06")
    }

    func testRepartoYCuerpo() throws {
        XCTAssertEqual(Libro.reparto(total: 1.4, noche: 0.5, copiloto: false, travesia: true), ["pic_day_tra": 0.9, "pic_night_tra": 0.5])
        XCTAssertEqual(Libro.reparto(total: 1.0, noche: 0, copiloto: true, travesia: false), ["sic_day_loc": 1.0])
        XCTAssertEqual(Libro.rutaSimulador(" local-1 "), "LOCAL 1")
        let v = VueloParaGuardar(aircraft_id: "a1", date: "2026-12-06", route: "SADF SADM", landings: 1, duration: 1.4,
                                 takeoff: "2026-12-06T17:05:00Z", landing: "2026-12-06T18:30:00Z",
                                 columnas: ["pic_day_tra": 1.4], imcPil: 0.3, purpose: "VP", remarks: "", clave_cliente: nil)
        let j = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(v)) as? [String: Any])
        XCTAssertEqual(j["IMC Pil"] as? Double, 0.3)
        XCTAssertTrue(j["pic_day_loc"] is NSNull, "una columna vacía va como null: en un PATCH borra lo que había")
        XCTAssertNil(j["clave_cliente"])
    }
}
