import AVFoundation

/// La voz en vuelo: habla por el auricular (o el parlante), baja lo que esté sonando y lo devuelve. Con la app
/// atrás también: el GPS la mantiene viva y `UIBackgroundModes` incluye `audio`.
@MainActor
final class Voz: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Voz()
    static let clave = "vector.voz"
    @Published var prendida = UserDefaults.standard.object(forKey: Voz.clave) as? Bool ?? true {
        didSet { UserDefaults.standard.set(prendida, forKey: Self.clave); if !prendida { sinte.stopSpeaking(at: .immediate) } }
    }
    private let sinte = AVSpeechSynthesizer()
    /// La argentina si está; si no, otra de Latinoamérica.
    private let voz = ["es-AR", "es-MX", "es-US", "es-ES"].lazy.compactMap { AVSpeechSynthesisVoice(language: $0) }.first

    private override init() { super.init(); sinte.delegate = self }

    func decir(_ texto: String, aunqueEsteApagada: Bool = false) {
        guard prendida || aunqueEsteApagada, !texto.isEmpty else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? s.setActive(true)
        let u = AVSpeechUtterance(string: texto)
        u.voice = voz
        u.rate = 0.48
        u.preUtteranceDelay = 0.15
        sinte.speak(u)
        #if DEBUG
        print("VOZ: \(texto)")
        #endif
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.soltar() } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.soltar() } }

    /// Devuelve el audio cuando no queda nada por decir.
    private func soltar() {
        guard !sinte.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
