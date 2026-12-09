import Foundation
import Security

/// Los tokens de la sesión, en el llavero del dispositivo (nunca en UserDefaults).
struct Tokens: Codable, Equatable {
    var access: String
    var refresh: String
    var userId: String
}

enum Llavero {
    private static let servicio = "ar.vectoraero.ios.sesion"

    /// Lo que hay en el llavero. `bloqueado` no es "no hay sesión": el teléfono todavía no se
    /// desbloqueó desde que prendió (la app puede arrancar en segundo plano por el GPS).
    enum Lectura { case tokens(Tokens), vacio, bloqueado }

    static func leer() -> Tokens? {
        if case .tokens(let t) = lectura() { return t }
        return nil
    }

    static func lectura() -> Lectura {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servicio,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var dato: AnyObject?
        let r = SecItemCopyMatching(q as CFDictionary, &dato)
        if r == errSecInteractionNotAllowed { return .bloqueado }
        guard r == errSecSuccess, let d = dato as? Data, let t = try? JSONDecoder().decode(Tokens.self, from: d) else { return .vacio }
        return .tokens(t)
    }

    /// Se actualiza en el lugar: borrar y volver a escribir dejaba la sesión sin guardar si la
    /// escritura fallaba en el medio, y el próximo arranque pedía la contraseña.
    @discardableResult
    static func guardar(_ t: Tokens) -> Bool {
        guard let d = try? JSONEncoder().encode(t) else { return false }
        let busca: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servicio]
        let cambio: [String: Any] = [
            kSecValueData as String: d,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let r = SecItemUpdate(busca as CFDictionary, cambio as CFDictionary)
        if r == errSecSuccess { return true }
        guard r == errSecItemNotFound else { return false }
        return SecItemAdd(busca.merging(cambio) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func borrar() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servicio]
        SecItemDelete(q as CFDictionary)
    }
}
