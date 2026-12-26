import AVFoundation

/// La voz en vuelo: habla por el auricular (o el parlante), baja lo que esté sonando y lo devuelve. Con la app
/// atrás también: el GPS la mantiene viva y `UIBackgroundModes` incluye `audio`.
@MainActor
final class Voz: ObservableObject {
    static let shared = Voz()
    static let clave = "vector.voz"
    @Published var prendida = UserDefaults.standard.object(forKey: Voz.clave) as? Bool ?? true {
        didSet { UserDefaults.standard.set(prendida, forKey: Self.clave); if !prendida { locutor.callar() } }
    }
    private let locutor = Locutor()

    func decir(_ texto: String, aunqueEsteApagada: Bool = false) {
        guard prendida || aunqueEsteApagada, !texto.isEmpty else { return }
        locutor.decir(texto)
        #if DEBUG
        print("VOZ: \(texto)")
        #endif
    }
}

/// Todo lo del sintetizador, en su propia cola. **Nunca en la principal**: buscar la voz o tomar el audio espera a
/// otro proceso del sistema, y si ése no contesta dejaba la pantalla de vuelo congelada (0.15).
private final class Locutor: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    /// Una frase que esperó más que esto ya no sirve: "en 3 millas" dicho tarde confunde.
    private static let vence: TimeInterval = 8
    private let cola = DispatchQueue(label: "ar.vectoraero.voz", qos: .userInitiated)
    // Sólo se tocan desde `cola`.
    private var sinte: AVSpeechSynthesizer?
    private var voz: AVSpeechSynthesisVoice?

    func decir(_ texto: String) {
        let pedida = Date.now
        cola.async { [self] in
            if sinte == nil {
                sinte = AVSpeechSynthesizer()
                sinte?.delegate = self
                // La argentina si está; si no, otra de Latinoamérica.
                voz = ["es-AR", "es-MX", "es-US", "es-ES"].lazy.compactMap { AVSpeechSynthesisVoice(language: $0) }.first
            }
            guard Date.now.timeIntervalSince(pedida) < Self.vence else { return }
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try? s.setActive(true)
            let u = AVSpeechUtterance(string: texto)
            u.voice = voz
            u.rate = 0.48
            u.preUtteranceDelay = 0.15
            sinte?.speak(u)
        }
    }

    func callar() { cola.async { [self] in sinte?.stopSpeaking(at: .immediate) } }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { soltar() }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { soltar() }

    /// Devuelve el audio cuando no queda nada por decir.
    private func soltar() {
        cola.async { [self] in
            guard sinte?.isSpeaking != true else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
