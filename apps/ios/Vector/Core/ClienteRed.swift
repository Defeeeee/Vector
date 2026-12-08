import Foundation
import UIKit

/// La red de pilotos, la Actividad y Vector Tracker **ya armados por la web** (`/api/app/red`,
/// `/api/app/actividad`, `/api/app/tracker`; `lib/red-app.ts`). La app no escribe fechas ("hace 5 min"),
/// ni decide qué dice el botón de seguir, ni arma el link de un vuelo compartido: los dibuja y manda las
/// acciones, que son las mismas server actions de la web.

// MARK: - Modelos

struct AutorRed: Decodable, Hashable {
    let handle: String
    let nombre: String
    let licencia: String?
    let avatarUrl: String?
    let iniciales: String
}

struct BotonSeguir: Decodable, Hashable {
    let texto: String
    /// `seguir`, `dejar-de-seguir` o `desbloquear`.
    let accion: String
    let confirmar: String?
    let principal: Bool
}

struct PilotoRed: Decodable, Identifiable, Hashable {
    let handle: String
    let nombre: String
    let licencia: String?
    let avatarUrl: String?
    let iniciales: String
    let visibilidad: String
    let relacion: String
    let boton: BotonSeguir?
    var id: String { handle }
    var autor: AutorRed { AutorRed(handle: handle, nombre: nombre, licencia: licencia, avatarUrl: avatarUrl, iniciales: iniciales) }
}

/// Las únicas horas que salen de la cuenta de un piloto hacia otros (invariante 14).
struct HorasPublicas: Decodable, Hashable {
    let total: Double
    let pic: Double
    let travesia: Double
    let noche: Double
    let instrumentos: Double
}

struct PerfilRed: Decodable, Hashable {
    struct Privado: Decodable, Hashable { let titulo: String; let mensaje: String }
    let handle: String
    let nombre: String
    let licencia: String?
    let avatarUrl: String?
    let iniciales: String
    let visibilidad: String
    let relacion: String
    let boton: BotonSeguir?
    let bio: String?
    let seguidores: Int
    let siguiendo: Int
    /// `nil` si no se pueden ver: no es lo mismo que cero horas.
    let horas: HorasPublicas?
    let privado: Privado?
    let link: String
    var autor: AutorRed { AutorRed(handle: handle, nombre: nombre, licencia: licencia, avatarUrl: avatarUrl, iniciales: iniciales) }
}

struct FotoRed: Decodable, Hashable {
    let url: String
    let ancho: Double
    let alto: Double
}

/// El vuelo de una publicación: la copia que guardó el backend al publicar, sin matrícula ni horas.
struct VueloRed: Decodable, Hashable {
    struct Punto: Decodable, Hashable { let codigo: String; let lat: Double; let lon: Double }
    let ruta: String?
    let datos: String?
    let puntos: [Punto]
    let recorrido: [[Double]]
}

struct PublicacionRed: Decodable, Identifiable, Hashable {
    let id: String
    let autor: AutorRed
    let texto: String?
    let fotos: [FotoRed]
    let vuelo: VueloRed?
    var aplausos: Int
    var aplaudida: Bool
    var comentarios: Int
    let esMia: Bool
    let fecha: String
    let fechaCompleta: String
}

struct ComentarioRed: Decodable, Identifiable, Hashable {
    let id: String
    let autor: AutorRed
    let texto: String
    let puedeBorrar: Bool
    let fecha: String
}

struct InicioRed: Decodable {
    let handle: String?
    let avatarUrl: String?
    let solicitudes: Int
    let actividadNueva: Int
    let perfil: PerfilRed?
    let publicaciones: [PublicacionRed]
    let siguiente: String?
    let feedDisponible: Bool
}

struct PaginaRed: Decodable {
    let publicaciones: [PublicacionRed]
    let siguiente: String?
}

struct PilotoConPublicaciones: Decodable {
    let perfil: PerfilRed
    let publicaciones: [PublicacionRed]
    let siguiente: String?
    let publicacionesDisponibles: Bool
}

struct EventoRed: Decodable, Hashable {
    let tipo: String
    let piloto: AutorRed
    let frase: String
    let cita: String?
    let nuevo: Bool
    let fecha: String
}

struct ActividadRed: Decodable {
    let handle: String?
    /// `nil`: no se pudo leer (no es "no hay").
    let eventos: [EventoRed]?
    let solicitudes: [PilotoRed]?
    let hayNuevo: Bool
}

struct SeguidorTracker: Decodable, Identifiable, Hashable {
    let id: String
    let rotulo: String
    let apodo: String?
    let estado: String
    let vinculado: Bool
    let link: String?
    let vencida: Bool
    let vence: String?
}

struct VueloCompartido: Decodable, Identifiable, Hashable {
    let id: String
    let url: String
    let trayecto: String
    let origen: String
    let salida: String?
    let vistas: String?
    let avionTipo: String?
    var asignados: [String]
}

struct TrackerRed: Decodable {
    let seguidores: [SeguidorTracker]?
    let compartidos: [VueloCompartido]?
    let textoInvitacion: String
}

enum ErrorRed: LocalizedError {
    case servidor(String)
    var errorDescription: String? { if case .servidor(let m) = self { return m }; return nil }
}

private struct ErrorDeLaWebRed: Decodable { let error: String? }
private struct EstadoAplauso: Decodable { let aplausos: Int; let aplaudida: Bool }
private struct ConRelacion: Decodable { let relacion: String }
private struct ConComentario: Decodable { let comentario: ComentarioRed }
private struct ConComentarios: Decodable { let comentarios: [ComentarioRed] }
private struct ConPilotos: Decodable { let pilotos: [PilotoRed] }
private struct ConSeguidor: Decodable { let seguidor: SeguidorTracker }
private struct ConSeguidorIds: Decodable { let seguidorIds: [String] }

// MARK: - Pedidos

extension Sesion {
    private var redURL: URL { Config.web.appending(path: "api/app/red") }

    private func conCursor(_ url: URL, _ antes: String?) -> URL {
        guard let antes else { return url }
        return url.appending(queryItems: [URLQueryItem(name: "antes", value: antes)])
    }

    /// Un POST JSON a una ruta de la app; el error vuelve con el texto de la web.
    private func accionRed(_ url: URL, _ cuerpo: [String: Any]) async throws -> Data {
        let (data, code) = try await enviarCrudo("POST", url, try JSONSerialization.data(withJSONObject: cuerpo))
        guard (200..<300).contains(code) else {
            throw ErrorRed.servidor((try? JSONDecoder().decode(ErrorDeLaWebRed.self, from: data))?.error ?? "No se pudo (\(code)).")
        }
        return data
    }

    /// Un GET que, si falla, trae el texto de la web (un 404 de un perfil es "ese piloto no existe").
    private func leerRed<T: Decodable>(_ t: T.Type, _ url: URL) async throws -> T {
        let (data, code) = try await enviar("GET", url)
        guard (200..<300).contains(code) else {
            throw ErrorRed.servidor((try? JSONDecoder().decode(ErrorDeLaWebRed.self, from: data))?.error ?? ErrorVector.servidor(code).localizedDescription)
        }
        return try Decodificar.json(t, data)
    }

    func inicioRed() async throws -> InicioRed {
        try await leerRed(InicioRed.self, redURL)
    }

    func masDelFeed(antes: String) async throws -> PaginaRed {
        try await leerRed(PaginaRed.self, conCursor(redURL, antes))
    }

    func pilotoRed(_ handle: String) async throws -> PilotoConPublicaciones {
        try await leerRed(PilotoConPublicaciones.self, redURL.appending(path: "piloto").appending(path: handle))
    }

    func masDelPiloto(_ handle: String, antes: String) async throws -> PaginaRed {
        try await leerRed(PaginaRed.self, conCursor(redURL.appending(path: "piloto").appending(path: handle), antes))
    }

    func buscarPilotos(_ q: String) async throws -> [PilotoRed] {
        let url = redURL.appending(path: "buscar").appending(queryItems: [URLQueryItem(name: "q", value: q)])
        return try await leerRed(ConPilotos.self, url).pilotos
    }

    func comentarios(_ publicacion: String) async throws -> [ComentarioRed] {
        try await leerRed(ConComentarios.self, redURL.appending(path: "comentarios").appending(path: publicacion)).comentarios
    }

    /// Devuelve cuántos aplausos quedaron y si es tuyo.
    func aplaudir(_ id: String, _ poner: Bool) async throws -> (Int, Bool) {
        let d = try await accionRed(redURL.appending(path: "accion"), ["accion": poner ? "aplaudir" : "desaplaudir", "id": id])
        let e = try Decodificar.json(EstadoAplauso.self, d)
        return (e.aplausos, e.aplaudida)
    }

    func comentar(_ id: String, _ texto: String) async throws -> ComentarioRed {
        try Decodificar.json(ConComentario.self, try await accionRed(redURL.appending(path: "accion"), ["accion": "comentar", "id": id, "texto": texto])).comentario
    }

    func borrarPublicacion(_ id: String) async throws {
        _ = try await accionRed(redURL.appending(path: "accion"), ["accion": "borrar-publicacion", "id": id])
    }

    func borrarComentario(_ id: String) async throws {
        _ = try await accionRed(redURL.appending(path: "accion"), ["accion": "borrar-comentario", "id": id])
    }

    /// `seguir`, `dejar-de-seguir` o `desbloquear`; devuelve la relación nueva.
    func seguir(_ handle: String, _ accion: String) async throws -> String {
        try Decodificar.json(ConRelacion.self, try await accionRed(redURL.appending(path: "accion"), ["accion": accion, "handle": handle])).relacion
    }

    func contestarSolicitud(_ handle: String, aceptar: Bool) async throws {
        _ = try await accionRed(redURL.appending(path: "accion"), ["accion": aceptar ? "aceptar-solicitud" : "rechazar-solicitud", "handle": handle])
    }

    /// Texto y hasta cuatro fotos, en `foto_0`…`foto_3` (un campo repetido el backend lo ignora). Las
    /// fotos van achicadas a 1600 px en JPEG, como hace la web en el navegador; el backend las vuelve a
    /// codificar sin EXIF.
    func publicar(texto: String, fotos: [Data]) async throws -> PublicacionRed {
        let limite = "vector-\(UUID().uuidString)"
        var cuerpo = Data()
        func campo(_ s: String) { cuerpo.append(Data(s.utf8)) }
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty {
            campo("--\(limite)\r\nContent-Disposition: form-data; name=\"texto\"\r\n\r\n\(t)\r\n")
        }
        for (i, f) in fotos.prefix(4).enumerated() {
            campo("--\(limite)\r\nContent-Disposition: form-data; name=\"foto_\(i)\"; filename=\"foto_\(i).jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
            cuerpo.append(f)
            campo("\r\n")
        }
        campo("--\(limite)--\r\n")
        let (data, code) = try await enviarMultipart(redURL.appending(path: "publicar"), cuerpo, limite: limite)
        guard (200..<300).contains(code) else {
            throw ErrorRed.servidor((try? JSONDecoder().decode(ErrorDeLaWebRed.self, from: data))?.error ?? "No se pudo publicar (\(code)).")
        }
        return try Decodificar.json(PublicacionRed.self, data)
    }

    /// Achica una foto de la fototeca a 1600 px del lado mayor, en JPEG. `nil` si no es una imagen.
    nonisolated static func fotoParaSubir(_ data: Data) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let lado = max(img.size.width, img.size.height)
        let escala = min(1, 1600 / max(lado, 1))
        let tam = CGSize(width: (img.size.width * escala).rounded(), height: (img.size.height * escala).rounded())
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        let chica = UIGraphicsImageRenderer(size: tam, format: formato).image { _ in img.draw(in: CGRect(origin: .zero, size: tam)) }
        return chica.jpegData(compressionQuality: 0.85)
    }

    // MARK: Actividad

    func actividad() async throws -> ActividadRed {
        try await leerRed(ActividadRed.self, Config.web.appending(path: "api/app/actividad"))
    }

    /// Apaga el punto rojo. Va recién con la pantalla a la vista, nunca al leer (invariante 15).
    func marcarActividadVista() async {
        _ = try? await enviar("POST", Config.web.appending(path: "api/app/actividad"))
    }

    // MARK: Vector Tracker

    private var trackerURL: URL { Config.web.appending(path: "api/app/tracker") }

    func tracker() async throws -> TrackerRed {
        try await leerRed(TrackerRed.self, trackerURL)
    }

    func invitarSeguidor(apodo: String) async throws -> SeguidorTracker {
        try Decodificar.json(ConSeguidor.self, try await accionRed(trackerURL, ["accion": "invitar", "apodo": apodo])).seguidor
    }

    func renombrarSeguidor(_ id: String, apodo: String) async throws {
        _ = try await accionRed(trackerURL, ["accion": "renombrar", "id": id, "apodo": apodo])
    }

    func quitarSeguidor(_ id: String) async throws {
        _ = try await accionRed(trackerURL, ["accion": "quitar", "id": id])
    }

    func asignarSeguidores(_ seguimientoId: String, _ ids: [String]) async throws -> [String] {
        try Decodificar.json(ConSeguidorIds.self, try await accionRed(trackerURL, ["accion": "asignar", "seguimientoId": seguimientoId, "seguidorIds": ids])).seguidorIds
    }

    func dejarDeCompartir(_ id: String) async throws {
        _ = try await accionRed(trackerURL, ["accion": "terminar", "id": id])
    }
}
