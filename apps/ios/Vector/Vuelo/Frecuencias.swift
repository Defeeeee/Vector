import Foundation

/*
 Con quién hablás a lo largo de la ruta (0.13): gemelo de `dependenciasDeRuta` y `enElAerodromo` de
 `apps/web/src/lib/firs.ts`, con los mismos casos (`VectorTests/casos-vuelo.json`).
 */

struct CambioDeDependencia: Equatable, Identifiable {
    /// Millas desde la salida (o desde donde estás) donde empezás a hablar con ésta.
    var desdeNm: Double
    var dependencia: Dependencia
    var id: String { "\(desdeNm)-\(dependencia.distintivo)" }
}

enum Frecuencias {
    /// La misma torre escrita distinto (TMA "MAR DEL PLATA TORRE", CTR "Mar del Plata Torre") es una sola.
    static func clave(_ d: Dependencia) -> String {
        "\(d.distintivo.uppercased())|\(d.mhz.map { String($0.prefix { !$0.isWhitespace }) }.joined(separator: ","))"
    }

    /// La dependencia más chica cada media milla, sin repetir. La salida y la llegada van a nivel del suelo; el
    /// resto, a `altitudFt`. `desdeElAire`: el primer punto es tu posición, no una salida.
    static func deRuta(_ puntos: [PuntoRuta], altitudFt: Double?, _ datos: DatosVuelo, desdeElAire: Bool = false, hastaNm: Double = .infinity) -> [CambioDeDependencia] {
        var cambios: [CambioDeDependencia] = []
        guard let primero = puntos.first else { return [] }
        func mirar(_ p: Punto, _ alt: Double?, _ nm: Double, _ extremo: PuntoRuta? = nil) {
            let d = extremo.map { enElAerodromo($0, datos) } ?? EnVuelo.dependencias(p, alt, datos).first
            guard let d, cambios.last.map({ clave($0.dependencia) != clave(d) }) ?? true else { return }
            cambios.append(.init(desdeNm: nm, dependencia: d))
        }
        mirar(primero.punto, desdeElAire ? altitudFt : 0, 0, desdeElAire ? nil : primero)
        var recorrido = 0.0
        for i in 1..<max(1, puntos.count) {
            let a = puntos[i - 1].punto, b = puntos[i].punto
            let d = Nav.distanciaNm(a, b), rumbo = Nav.rumboVerdadero(a, b)
            let pasos = max(1, Int((d / 0.5).rounded(.up)))
            for k in 1...pasos {
                let nm = recorrido + d * Double(k) / Double(pasos)
                if nm > hastaNm { return cambios }
                let llegada = i == puntos.count - 1 && k == pasos
                mirar(k == pasos ? b : Nav.puntoDesde(a, rumbo, d * Double(k) / Double(pasos)), llegada ? 0 : altitudFt, nm, llegada ? puntos[i] : nil)
            }
            recorrido += d
        }
        return cambios
    }

    /// En el suelo de un aeródromo: la torre de su CTR o ATZ, la suya si es controlado o su canal de llamada.
    static func enElAerodromo(_ p: PuntoRuta, _ datos: DatosVuelo) -> Dependencia? {
        let en = EnVuelo.dependencias(p.punto, 0, datos).first
        if en?.tipo == .torre { return en }
        let c = p.codigo.uppercased()
        guard let ad = datos.aerodromos.first(where: { $0.icao == c || $0.local == c }) else { return en }
        if let t = ad.torre { return Dependencia(tipo: .torre, donde: "\(ad.nombre) · controlado", distintivo: t.distintivo, mhz: t.mhz) }
        guard ad.controlado == false else { return en }
        // ENR 1.1, Anexo BRAVO: debajo de una TMA, el circuito va "a una altura máxima de 1.500 pies".
        let bajoTma = datos.espacios.contains { $0.tipo == "TMA" && EnVuelo.dentro($0, p.punto) }
        let notas = [ad.canal.isEmpty ? "Sin canal publicado (ni en MADHEL ni en la lista de la zona)." : nil,
                     bajoTma ? "Debajo de la TMA: circuito a 1.500 ft como máximo (ENR 1.1, Anexo BRAVO)." : nil].compactMap { $0 }
        return Dependencia(tipo: .aerodromo, donde: "\(ad.nombre) · no controlado",
                           distintivo: ad.canal.isEmpty ? "Aeródromo no controlado" : "Canal de llamada", mhz: ad.canal,
                           nota: notas.isEmpty ? nil : notas.joined(separator: " "))
    }

    /// El próximo cambio sobre lo que queda de ruta: a quién llamás después y a cuántas millas.
    static func siguiente(_ aqui: Punto, _ altitudFt: Double?, resto: [PuntoRuta], _ datos: DatosVuelo, hastaNm: Double = 80) -> CambioDeDependencia? {
        guard !resto.isEmpty, let ahora = EnVuelo.dependencias(aqui, altitudFt, datos).first else { return nil }
        let desde = PuntoRuta(codigo: "", nombre: "", lat: aqui.lat, lon: aqui.lon)
        return deRuta([desde] + resto, altitudFt: altitudFt, datos, desdeElAire: true, hastaNm: hastaNm)
            .first { $0.desdeNm > 0 && $0.dependencia.distintivo != ahora.distintivo }
    }
}
