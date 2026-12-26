import Foundation

/// El circuito de tránsito de una cabecera (0.15): de qué lado, a qué altura, con qué rumbos y dibujado.
///
/// - El lado es el publicado (AIP o MADHEL, ya leído por `lib/circuito.ts` de la web) o, si no hay nada, la regla
///   general de la RAAC 91.128(a)(3): virajes a la izquierda. Publicado y no entendido = nil: no se dibuja.
/// - La altura es la publicada o **la que usa el piloto** (`alturaHabitual`): no hay una general en la norma, así
///   que se muestra como supuesto.
/// - El dibujo es orientativo: el umbral sale del centro del aeródromo y el largo de la pista.
struct Circuito: Equatable {
    enum Lado: String { case izquierda = "I", derecha = "D" }

    var cabecera: String
    var rumboT: Double
    var lado: Lado?
    /// El AIP, MADHEL o la norma.
    var fuente: String
    /// Lo publicado, tal cual. nil = no publica nada.
    var texto: String?
    var alturaAglFt: Double
    var alturaPublicada: Bool
    var alturaMaxFt: Double?
    var elevacionFt: Double?

    /// Sobre el nivel del mar, a los 50 ft: lo que se mira en el altímetro. nil sin la elevación.
    var altitudFt: Double? { elevacionFt.map { (($0 + alturaAglFt) / 50).rounded() * 50 } }

    /// Los rumbos verdaderos de cada pierna.
    var inicialT: Double { (rumboT + 180).truncatingRemainder(dividingBy: 360) }
    var basicaT: Double? { lado.map { (rumboT + ($0 == .izquierda ? 90 : 270)).truncatingRemainder(dividingBy: 360) } }

    static func cabeceras(_ a: DatosVuelo.Aerodromo) -> [(nombre: String, rumboT: Double, largoFt: Double?)] {
        a.pistas.flatMap { p in
            let n = p.nombre.split(separator: "/").map { numero(String($0)) }
            return n.count == 2 ? [(n[0], p.rumboT, p.largoFt), (n[1], (p.rumboT + 180).truncatingRemainder(dividingBy: 360), p.largoFt)] : []
        }
    }

    /// "5" → "05", "1L" → "01L".
    static func numero(_ s: String) -> String { s.prefix { $0.isNumber }.count == 1 ? "0" + s : s }

    /// La cabecera con más viento de frente (RAAC 91.128(a)(4)); entre parejas, la más larga. Con menos de 3 kt
    /// el viento no elige.
    static func porViento(_ a: DatosVuelo.Aerodromo, de: Double?, kt: Double) -> (cabecera: String, frente: Double, cruzado: Double)? {
        guard let de, kt >= 3 else { return nil }
        return cabeceras(a).map { c in
            let x = (de - c.rumboT) * .pi / 180
            return (c.nombre, cos(x) * kt, abs(sin(x)) * kt, c.largoFt ?? 0)
        }
        .max { abs($0.1 - $1.1) > 0.5 ? $0.1 < $1.1 : $0.3 < $1.3 }.map { ($0.0, $0.1, $0.2) }
    }

    static func de(_ a: DatosVuelo.Aerodromo, cabecera: String, general: DatosVuelo.CircuitoGeneral?, alturaHabitual: Double) -> Circuito? {
        guard let c = cabeceras(a).first(where: { $0.nombre == cabecera }) else { return nil }
        let p = a.circuito
        // Sin nada publicado de esta cabecera, la regla; publicado como null, no se sabe.
        let lado = p.map { $0.lados[cabecera] ?? general?.lado } ?? general?.lado
        let habitual = min(alturaHabitual, p?.alturaMaxFt ?? .infinity)
        return Circuito(cabecera: cabecera, rumboT: c.rumboT, lado: lado.flatMap(Lado.init), fuente: p?.fuente ?? general?.fuente ?? "",
                        texto: p?.texto, alturaAglFt: p?.alturaFt ?? habitual, alturaPublicada: p?.alturaFt != nil, alturaMaxFt: p?.alturaMaxFt, elevacionFt: a.elevacionFt)
    }

    struct Pierna: Equatable { var nombre: String; var desde: Punto; var hasta: Punto; var rumboT: Double }

    static let costadoNm = 0.8, basicaNm = 0.7

    /// Las piernas, de la inicial a la final. Vacío si no se sabe el lado.
    func piernas(_ a: DatosVuelo.Aerodromo) -> [Pierna] {
        guard let lado else { return [] }
        let centro = Punto(lat: a.lat, lon: a.lon)
        let largo = Self.cabeceras(a).first { $0.nombre == cabecera }?.largoFt ?? 3000
        let media = largo / 6076.12 / 2, afuera = rumboT + (lado == .izquierda ? 270 : 90)
        let umbral = Nav.puntoDesde(centro, rumboT + 180, media), fin = Nav.puntoDesde(centro, rumboT, media)
        let entrada = Nav.puntoDesde(fin, afuera, Self.costadoNm)
        let giro = Nav.puntoDesde(umbral, rumboT + 180, Self.basicaNm), vuelta = Nav.puntoDesde(giro, afuera, Self.costadoNm)
        return [.init(nombre: "Inicial", desde: entrada, hasta: vuelta, rumboT: inicialT),
                .init(nombre: "Básica", desde: vuelta, hasta: giro, rumboT: basicaT!),
                .init(nombre: "Final", desde: giro, hasta: umbral, rumboT: rumboT)]
    }
}
