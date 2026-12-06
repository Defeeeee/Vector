import SwiftUI

struct IngresoView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var email = ""
    @State private var contrasena = ""
    @State private var error: String?
    @State private var enviando = false
    @FocusState private var foco: Campo?
    enum Campo { case email, contrasena }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Image("Isotipo").resizable().scaledToFit().frame(width: 56)
                    .padding(.top, 48)
                VStack(alignment: .leading, spacing: 10) {
                    Rotulo(texto: "Bitácora de vuelo", punto: true)
                    Text("Entrá a Vector")
                        .font(Tema.display(34))
                        .foregroundStyle(Tema.texto)
                    Text("Con el mismo email y contraseña de vectoraero.ar.")
                        .font(Tema.display(15, .regular))
                        .foregroundStyle(Tema.tenue)
                }
                VStack(spacing: 14) {
                    campo("Email") {
                        TextField("", text: $email, prompt: Text("vos@ejemplo.com").foregroundStyle(Tema.apagado))
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($foco, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { foco = .contrasena }
                    }
                    campo("Contraseña") {
                        SecureField("", text: $contrasena)
                            .textContentType(.password)
                            .focused($foco, equals: .contrasena)
                            .submitLabel(.go)
                            .onSubmit { Task { await entrar() } }
                    }
                }
                if let error {
                    Text(error).font(Tema.display(14, .medium)).foregroundStyle(Tema.mal)
                }
                Button {
                    Task { await entrar() }
                } label: {
                    HStack {
                        if enviando { ProgressView().tint(Tema.noche) }
                        Text(enviando ? "Entrando…" : "Entrar")
                    }
                    .font(Tema.display(16))
                    .foregroundStyle(Tema.noche)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(Tema.cian))
                }
                .disabled(enviando || email.isEmpty || contrasena.isEmpty)
                .opacity(email.isEmpty || contrasena.isEmpty ? 0.5 : 1)

                Link(destination: Config.web.appending(path: "register")) {
                    Text("¿No tenés cuenta? Creala en vectoraero.ar")
                        .font(Tema.display(14, .medium))
                        .foregroundStyle(Tema.cian)
                }
                Text("Ingresar con Google todavía no está en la app: si entrás así en la web, creá una contraseña desde \"Olvidé mi contraseña\".")
                    .font(Tema.display(12, .regular))
                    .foregroundStyle(Tema.apagado)
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func campo<C: View>(_ titulo: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Rotulo(texto: titulo)
            c()
                .font(Tema.display(17, .medium))
                .foregroundStyle(Tema.texto)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1) }
        }
    }

    private func entrar() async {
        guard !enviando, !email.isEmpty, !contrasena.isEmpty else { return }
        enviando = true
        error = nil
        defer { enviando = false }
        do { try await sesion.ingresar(email: email, contrasena: contrasena) } catch {
            self.error = error.localizedDescription
        }
    }
}
