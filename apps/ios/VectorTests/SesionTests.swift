import XCTest
@testable import Vector

/// Un servidor de mentira para la sesión: lo que no sea `/refresh` contesta 401 al token viejo
/// y 200 al nuevo; `/refresh` contesta lo que diga el test.
private final class ServidorFalso: URLProtocol {
    nonisolated(unsafe) static var codigoRefresh = 200
    nonisolated(unsafe) static var refrescos = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let code: Int
        var cuerpo = Data("{}".utf8)
        if url.path.hasSuffix("/refresh") {
            ServidorFalso.refrescos += 1
            code = ServidorFalso.codigoRefresh
            if code == 200 { cuerpo = Data(#"{"access_token":"nuevo","refresh_token":"r2","user_id":"u"}"#.utf8) }
        } else {
            code = request.value(forHTTPHeaderField: "Authorization") == "Bearer nuevo" ? 200 : 401
        }
        let r = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: cuerpo)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class SesionTests: XCTestCase {
    override func setUp() async throws {
        URLProtocol.registerClass(ServidorFalso.self)
        ServidorFalso.refrescos = 0
        Llavero.guardar(Tokens(access: "viejo", refresh: "r1", userId: "u"))
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(ServidorFalso.self)
        Llavero.borrar()
    }

    private func sesion() async -> Sesion {
        let s = Sesion()
        await s.arrancar()
        XCTAssertEqual(s.estado, .adentro)
        return s
    }

    func testUnTropiezoAlRenovarNoCierraLaSesion() async {
        for codigo in [502, 503, 500, 0] {
            ServidorFalso.codigoRefresh = codigo
            let s = await sesion()
            do { _ = try await s.pedir(Config.api.appending(path: "profiles")); XCTFail("tenía que fallar") } catch {}
            XCTAssertEqual(s.estado, .adentro, "un \(codigo) al renovar no es sesión vencida")
            XCTAssertEqual(Llavero.leer()?.refresh, "r1")
        }
    }

    func testElRechazoDelTokenSiCierraLaSesion() async {
        ServidorFalso.codigoRefresh = 401
        let s = await sesion()
        do { _ = try await s.pedir(Config.api.appending(path: "profiles")); XCTFail("tenía que fallar") } catch {}
        XCTAssertEqual(s.estado, .afuera)
        XCTAssertNil(Llavero.leer())
    }

    func testRenuevaGuardaLosDosYReintenta() async throws {
        ServidorFalso.codigoRefresh = 200
        let s = await sesion()
        _ = try await s.pedir(Config.api.appending(path: "profiles"))
        XCTAssertEqual(Llavero.leer(), Tokens(access: "nuevo", refresh: "r2", userId: "u"))
        XCTAssertEqual(ServidorFalso.refrescos, 1)
    }

    func testVencimientoDelJwt() {
        // {"exp":1700000000} en base64url, sin firma que importe.
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJleHAiOjE3MDAwMDAwMDB9.x"
        XCTAssertEqual(Sesion.vencimiento(jwt), Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertNil(Sesion.vencimiento("no-es-un-jwt"))
    }
}
