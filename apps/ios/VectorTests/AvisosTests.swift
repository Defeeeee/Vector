import XCTest
@testable import Vector

/// La pantalla que abre cada aviso push. Las `url` son las que manda el backend hoy
/// (`services/avisos.py`, `seguidores.py`, `importaciones_libro.py`).
final class AvisosTests: XCTestCase {
    func testLaRed() {
        XCTAssertEqual(Atajos.pedido(paraAviso: "/dashboard/pilotos/actividad"), .actividad)
        XCTAssertEqual(Atajos.pedido(paraAviso: "/dashboard/pilotos"), .red)
        XCTAssertEqual(Atajos.pedido(paraAviso: "/dashboard/pilotos/fede"), .piloto("fede"))
        XCTAssertEqual(Atajos.pedido(paraAviso: "/dashboard/pilotos/buscar"), .red)
    }

    func testPlanYHangar() {
        XCTAssertEqual(Atajos.pedido(paraAviso: "/dashboard/plan-de-vuelo/3f1c0e9a-1b2c-4d5e-8f90-123456789abc"),
                       .plan("3f1c0e9a-1b2c-4d5e-8f90-123456789abc"))
        XCTAssertEqual(Atajos.pedido(paraAviso: "/dashboard/settings"), .hangar)
    }

    func testLoQueVaAlNavegador() {
        let token = String(repeating: "v", count: 40)
        XCTAssertEqual(Atajos.pedido(paraAviso: "/vuelo/\(token)"), .web(Config.tracker.appending(path: "seguir").appending(path: token)))
        guard case .web(let u) = Atajos.pedido(paraAviso: "/dashboard/log-flight/import?importacion=abc") else { return XCTFail("el importador va a la web") }
        XCTAssertEqual(u.host, Config.web.host)
        XCTAssertEqual(u.path, "/dashboard/log-flight/import")
        XCTAssertEqual(u.query, "importacion=abc")
    }

    func testNadaRaro() {
        XCTAssertNil(Atajos.pedido(paraAviso: nil))
        XCTAssertNil(Atajos.pedido(paraAviso: "/dashboard"))
        XCTAssertNil(Atajos.pedido(paraAviso: "https://otro.sitio/dashboard/pilotos"))
        XCTAssertNil(Atajos.pedido(paraAviso: "//otro.sitio/dashboard/pilotos"))
        XCTAssertNil(Atajos.pedido(paraAviso: "/vuelo/a%2F..%2Fb"))
        XCTAssertNil(Atajos.pedido(paraAviso: "/dashboard/plan-de-vuelo/x/y"))
    }
}
