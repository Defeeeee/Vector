import SwiftUI

struct IngresoView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var email = ""
    @State private var contrasena = ""
    @State private var error: String?
    @State private var enviando = false
    @FocusState private var foco: Campo?
    enum Campo { case email, contrasena }

    private var listo: Bool { !email.isEmpty && !contrasena.isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    Image("IconoMarca")
                        .resizable().scaledToFit()
                        .frame(width: 88, height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: Tema.cian.opacity(0.25), radius: 24, y: 8)
                    Text("Vector").font(.largeTitle.weight(.bold))
                    Text("Tu bitácora de vuelo, siempre al día.")
                        .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.top, 56)

                VStack(spacing: 12) {
                    campo("envelope.fill") {
                        TextField("Email", text: $email)
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($foco, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { foco = .contrasena }
                    }
                    campo("lock.fill") {
                        SecureField("Contraseña", text: $contrasena)
                            .textContentType(.password)
                            .focused($foco, equals: .contrasena)
                            .submitLabel(.go)
                            .onSubmit { Task { await entrar() } }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Tema.mal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity)
                    }
                }

                Button { Task { await entrar() } } label: {
                    ZStack {
                        Text("Entrar").opacity(enviando ? 0 : 1)
                        if enviando { ProgressView().tint(Tema.noche) }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Tema.cian)
                .foregroundStyle(Tema.noche)
                .disabled(!listo || enviando)

                VStack(spacing: 10) {
                    Link("¿No tenés cuenta? Creala en vectoraero.ar", destination: Config.web.appending(path: "register"))
                        .font(.subheadline.weight(.medium))
                    Link("Olvidé mi contraseña", destination: Config.web.appending(path: "recover"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Tema.noche)
        .animation(.snappy, value: error)
    }

    private func campo<C: View>(_ icono: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icono).foregroundStyle(.secondary).frame(width: 20)
            c()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .background(Tema.tarjeta, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tema.borde))
    }

    private func entrar() async {
        guard !enviando, listo else { return }
        enviando = true
        error = nil
        defer { enviando = false }
        do { try await sesion.ingresar(email: email, contrasena: contrasena) } catch {
            self.error = error.localizedDescription
        }
    }
}
