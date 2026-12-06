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

    static func leer() -> Tokens? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servicio,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var dato: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &dato) == errSecSuccess, let d = dato as? Data else { return nil }
        return try? JSONDecoder().decode(Tokens.self, from: d)
    }

    static func guardar(_ t: Tokens) {
        borrar()
        guard let d = try? JSONEncoder().encode(t) else { return }
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servicio,
            kSecValueData as String: d,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func borrar() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servicio]
        SecItemDelete(q as CFDictionary)
    }
}
