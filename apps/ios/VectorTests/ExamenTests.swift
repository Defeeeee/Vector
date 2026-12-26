import XCTest
@testable import Vector

/// La navegación de examen (0.16).
final class ExamenTests: XCTestCase {
    /// 60 NM al este, variación 9° oeste, TAS 100 y viento del norte de 20 kt.
    private let tramo = Examen.Tramo(desde: .init(codigo: "A", nombre: "", lat: 0, lon: -58), hasta: .init(codigo: "B", nombre: "", lat: 0, lon: -57), variacionW: 9)
    private func ejercicio(_ v: Viento = .init(direccion: 0, velocidad: 20)) -> Examen.Ejercicio { .init(tramos: [tramo], tasKt: 100, consumoLph: 30, viento: v) }

    func testSolucion() throws {
        let s = try XCTUnwrap(Examen.resolver(tramo, ejercicio()))
        XCTAssertEqual(s.nm, 60, accuracy: 0.1); XCTAssertEqual(s.derrotaM, 99, accuracy: 0.1)
        // El viento viene de la izquierda: la nariz va a la izquierda, asin(0,2) = 11,5°.
        XCTAssertEqual(s.correccion, -11.54, accuracy: 0.01); XCTAssertEqual(s.rumboM, 87.5, accuracy: 0.1)
        XCTAssertEqual(s.gs, 97.98, accuracy: 0.01); XCTAssertEqual(s.minutos, 36.7, accuracy: 0.1); XCTAssertEqual(s.litros, 18.4, accuracy: 0.1)
        XCTAssertNil(Examen.resolver(tramo, ejercicio(.init(direccion: 0, velocidad: 120))))
    }

    func testBienYVacio() {
        let n = Examen.corregir(tramo, ejercicio(), [.distancia: 61, .derrota: 97, .rumbo: 88, .gs: 98, .tiempo: 37])
        XCTAssertEqual(n[.litros], .vacio)
        XCTAssertTrue(Examen.Campo.allCases.filter { $0 != .litros }.allSatisfy { n[$0] == .bien })
        // Cerca del norte, 359 y 1 están a dos grados.
        XCTAssertEqual(Examen.giro(359 - 1), -2)
    }

    /// Dice de dónde salió el número.
    func testPorQue() {
        func mal(_ c: Examen.Campo, _ v: Double, _ e: Examen.Ejercicio? = nil) -> String? {
            if case .mal(let m)? = Examen.corregir(tramo, e ?? ejercicio(), [c: v])[c] { return m }; return "no está mal"
        }
        XCTAssertTrue(mal(.derrota, 90)!.contains("verdadera")); XCTAssertTrue(mal(.derrota, 81)!.contains("oeste se suma")); XCTAssertTrue(mal(.derrota, 279)!.contains("recíproca"))
        XCTAssertTrue(mal(.rumbo, 99)!.contains("falta corregir")); XCTAssertTrue(mal(.rumbo, 110.5)!.contains("otro lado"))
        XCTAssertTrue(mal(.distancia, 111)!.contains("kilómetros"))
        let deFrente = ejercicio(.init(direccion: 90, velocidad: 20))
        XCTAssertTrue(mal(.gs, 100, deFrente)!.contains("TAS")); XCTAssertTrue(mal(.gs, 120, deFrente)!.contains("de dónde viene"))
        XCTAssertTrue(mal(.tiempo, 36, deFrente)!.contains("TAS")); XCTAssertNil(mal(.gs, 60, deFrente))
    }

    /// Un error de antes no se cobra dos veces.
    func testArrastre() {
        let e = ejercicio(.init(direccion: 90, velocidad: 20)) // GS 80, 45 min, 22,5 L
        let n = Examen.corregir(tramo, e, [.distancia: 60, .derrota: 81, .rumbo: 81, .gs: 100, .tiempo: 36, .litros: 18])
        guard case .mal = n[.derrota], case .mal = n[.gs], case .arrastre = n[.rumbo], case .arrastre = n[.tiempo], case .arrastre = n[.litros] else { return XCTFail("\(n)") }
        XCTAssertEqual(n.values.filter(\.suma).count, 4)
    }

    func testLeer() {
        XCTAssertEqual(Examen.leer(" 12,5 ", .litros), 12.5); XCTAssertEqual(Examen.leer("1:05", .tiempo), 65)
        XCTAssertNil(Examen.leer("1:05", .gs)); XCTAssertNil(Examen.leer("", .gs)); XCTAssertNil(Examen.leer("-3", .gs)); XCTAssertNil(Examen.leer("0:75", .tiempo))
    }

    /// Con los aeródromos de verdad: siempre se puede volar y no vuelve sobre sus pasos.
    func testInventar() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Vector/Recursos/datos-vuelo.json")
        let d = try JSONDecoder().decode(DatosVuelo.self, from: Data(contentsOf: url))
        var azar = Semilla(x: 7)
        for _ in 0..<200 {
            let e = try XCTUnwrap(Examen.inventar(d.aerodromos, cerca: .init(lat: -34.45, lon: -58.59), tramos: 3, tasKt: 90, consumoLph: 24, variacion: { _ in 9.4 }, con: &azar))
            XCTAssertEqual(Set(e.tramos.map(\.desde.codigo) + [e.tramos.last!.hasta.codigo]).count, e.tramos.count + 1)
            for t in e.tramos {
                let s = try XCTUnwrap(Examen.resolver(t, e))
                XCTAssertTrue((15...60).contains(s.nm)); XCTAssertEqual(t.variacionW, 9); XCTAssertEqual(Examen.pasos(t, e).count, 5)
                let justo = Dictionary(uniqueKeysWithValues: Examen.Campo.allCases.map { ($0, s.valor($0).rounded()) })
                XCTAssertTrue(Examen.corregir(t, e, justo).values.allSatisfy { $0 == .bien })
            }
        }
        XCTAssertNil(Examen.inventar([], cerca: .init(lat: -34, lon: -58), tramos: 2, tasKt: 90, consumoLph: 24, variacion: { _ in 9 }, con: &azar))
    }
    private struct Semilla: RandomNumberGenerator { var x: UInt64; mutating func next() -> UInt64 { x = x &* 6364136223846793005 &+ 1442695040888963407; return x ^ (x >> 29) } }
}
