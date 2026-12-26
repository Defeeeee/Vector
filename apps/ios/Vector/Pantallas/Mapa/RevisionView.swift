import SwiftUI

// «Que la revise tu instructor» (0.16): mandar la navegación, leer lo que comentó y mandarla corregida.

private struct Raya: View { var body: some View { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) } }

/// En «Plan», abajo de todo: las dos cosas de la escuela.
struct EscuelaDelPlan: View {
    let abrir: (MapaView.Hoja) -> Void
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var revisiones = Revisiones.shared

    var body: some View {
        let r = revisiones.deLaRuta(activa.puntos)
        VStack(spacing: 0) {
            fila("person.line.dotted.person", "Que la revise tu instructor", r?.estado ?? "Le mandás un link y te la comenta, sin cuenta") { abrir(r.map { .revision($0.id) } ?? .mandarARevisar) }
            fila("pencil.and.ruler", "Calcularla a mano", "Como en el examen: la hacés vos y te la corrijo") { abrir(.examen) }
        }
    }

    private func fila(_ i: String, _ t: String, _ d: String, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            HStack(spacing: 14) {
                Image(systemName: i).font(.system(size: 17, weight: .semibold)).foregroundStyle(Tema.cian).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) { Text(t).font(.subheadline.weight(.semibold)); Text(d).font(.footnote).foregroundStyle(.secondary) }.multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Raya() }
    }
}

/// Sobre el mapa, en tierra: lo que falta corregir de la ruta que se está mirando.
struct BandaDeRevision: View {
    let revision: RevisionNav
    let abrir: () -> Void
    var body: some View {
        Button(action: abrir) {
            HStack(spacing: 10) {
                Image(systemName: "text.bubble.fill")
                Text(revision.estado).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian)
            .padding(.horizontal, 18).frame(minHeight: 44).background(Tema.cian.opacity(0.14)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MandarARevisar: View {
    let avion: Avion?
    let alCrear: (RevisionNav) -> Void
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var activa = RutaActiva.shared
    @State private var nota = ""
    @State private var mandando = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(activa.ruta.texto).font(Tema.mono(18, .semibold))
                CampoDeNota(texto: $nota, ayuda: "¿Qué querés que te mire?")
                Text("Quien abra el link ve tu nombre de pila, la ruta con sus tiempos y combustible, el viento y el modelo del avión. No ve la matrícula ni tu bitácora. No necesita cuenta. Dura 30 días y lo podés borrar antes.")
                    .font(.footnote).foregroundStyle(.secondary)
                if avion == nil { Label("Sin avión elegido, va sin tiempos ni combustible.", systemImage: "exclamationmark.triangle.fill").font(.footnote.weight(.semibold)).foregroundStyle(Tema.aviso) }
                if let error { Text(error).font(.footnote).foregroundStyle(Tema.mal) }
                BotonLleno("Crear el link", ocupado: mandando) { Task { await crear() } }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Tema.noche)
        .navigationTitle("Que la revise tu instructor")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func crear() async {
        guard let d = NavegacionARevisar.deLaRuta(activa, avion: avion, salida: activa.salida) else { error = "Armá la ruta con al menos dos puntos."; return }
        mandando = true; error = nil
        defer { mandando = false }
        do { alCrear(try await Revisiones.shared.crear(sesion, d, nota: nota.trimmingCharacters(in: .whitespacesAndNewlines))) } catch { self.error = error.localizedDescription }
    }
}

struct RevisionesView: View {
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var revisiones = Revisiones.shared
    let elegir: (RevisionNav) -> Void

    var body: some View {
        List {
            ForEach(revisiones.todas ?? []) { r in
                Button { elegir(r) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.datos.nombres.joined(separator: " ")).font(Tema.mono(16, .semibold)).lineLimit(1)
                        Text(r.estado).font(.footnote).foregroundStyle(r.sinCorregir > 0 ? Tema.cian : .secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listRowBackground(Color.clear)
            Group {
                if let e = revisiones.error, revisiones.todas == nil { Text(e).foregroundStyle(Tema.aviso) }
                else if revisiones.todas == nil { ProgressView() }
                else if revisiones.todas?.isEmpty == true { Text("Armá una ruta y en «Plan» tocá «Que la revise tu instructor». Lo que te comente aparece acá y sobre el mapa.").foregroundStyle(.secondary) }
            }
            .font(.subheadline).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(Tema.noche)
        .navigationTitle("Revisiones del instructor").navigationBarTitleDisplayMode(.inline)
        .refreshable { await revisiones.cargar(sesion) }
        .task { await revisiones.cargar(sesion) }
    }
}

struct RevisionView: View {
    let id: String
    let avion: Avion?
    /// Lleva el mapa a ese lugar, con la ruta de la revisión puesta.
    let verEnElMapa: (RevisionNav, Punto?) -> Void
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @ObservedObject private var revisiones = Revisiones.shared
    @ObservedObject private var activa = RutaActiva.shared
    @State private var respuesta = ""
    @State private var nota = ""
    @State private var ocupado: String?
    @State private var error: String?
    @State private var confirmar = false

    var body: some View {
        ScrollView {
            if let r = revisiones.todas?.first(where: { $0.id == id }) { contenido(r) }
            else { Text("Esta revisión ya no está: venció o se borró.").foregroundStyle(.secondary).padding(20) }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Tema.noche)
        .navigationTitle("Revisión").navigationBarTitleDisplayMode(.inline)
        .refreshable { await revisiones.cargar(sesion) }
        .task { await revisiones.cargar(sesion) }
    }

    private func contenido(_ r: RevisionNav) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(r.datos.nombres.joined(separator: "  ")).font(Tema.mono(19, .semibold))
                Text(r.sinCorregir > 0 ? r.estado : r.visto_por.map { "La marcó como vista \($0)\(fecha(r.visto_at).map { ", el \($0)" } ?? "")" } ?? r.estado).font(.subheadline).foregroundStyle(.secondary)
                ShareLink(item: r.url, message: Text("¿Me revisás esta navegación?")) {
                    Label("Mandar el link", systemImage: "square.and.arrow.up").font(.headline).foregroundStyle(Tema.noche).frame(maxWidth: .infinity, minHeight: 50).background(Tema.cian, in: Capsule())
                }
                .buttonStyle(.plain).padding(.top, 10)
                Button { verEnElMapa(r, nil) } label: { Text("Ver la ruta en el mapa").font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
            .padding(20)
            if let error { Text(error).font(.subheadline).foregroundStyle(Tema.mal).padding(.horizontal, 20).padding(.bottom, 12) }
            otraVersion(r)
            titulo("Comentarios")
            if r.comentarios.isEmpty { Text("Todavía no hay. Cuando te comente algo, lo ves acá y sobre el mapa al abrir la app.").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.bottom, 14) }
            ForEach(Array(r.comentarios.enumerated()), id: \.element.id) { n, c in comentario(r, c, n + 1) }
            VStack(alignment: .leading, spacing: 10) {
                CampoDeNota(texto: $respuesta, ayuda: "Contestale")
                if !limpio(respuesta).isEmpty {
                    BotonLleno("Mandar la respuesta", ocupado: ocupado == "respuesta") { hacer("respuesta") { try await revisiones.contestar(sesion, r.id, limpio(respuesta)); respuesta = "" } }
                }
            }
            .padding(20).overlay(alignment: .top) { Raya() }
            VStack(alignment: .leading, spacing: 4) {
                Button(role: .destructive) { confirmar = true } label: { Text("Borrar la revisión").font(.subheadline.weight(.semibold)).foregroundStyle(Tema.mal).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
                Text("El link vence el \(fecha(r.vence_at)?.prefix(5) ?? "—"). Que la marquen como vista no es una autorización: Vector no verifica quién abre el link.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { Raya() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("¿Borrar la revisión?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { hacer("borrar") { try await revisiones.borrar(sesion, r.id); cerrar() } }
        } message: { Text("El link deja de andar y los comentarios se pierden.") }
    }

    /// Sólo si lo que hay en el mapa sale y llega a los mismos lugares pero ya no es lo que se mandó.
    @ViewBuilder
    private func otraVersion(_ r: RevisionNav) -> some View {
        if let d = NavegacionARevisar.deLaRuta(activa, avion: avion, salida: activa.salida), case let cambios = d.cambios(desde: r.datos), !cambios.isEmpty,
           d.puntos.first?.codigo == r.datos.puntos.first?.codigo, d.puntos.last?.codigo == r.datos.puntos.last?.codigo {
            VStack(alignment: .leading, spacing: 10) {
                Text("Lo que mandaste cambió").font(.headline)
                ForEach(cambios, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
                CampoDeNota(texto: $nota, ayuda: "Contale qué cambiaste")
                BotonLleno("Mandar la versión \(r.version + 1)", ocupado: ocupado == "version") { hacer("version") { try await revisiones.otraVersion(sesion, r.id, d, nota: limpio(nota)); nota = "" } }
                Text("Va al mismo link: no hace falta que se lo mandes de nuevo.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20).overlay(alignment: .top) { Raya() }
        }
    }

    private func comentario(_ r: RevisionNav, _ c: RevisionNav.Comentario, _ n: Int) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)").font(Tema.mono(15, .semibold)).foregroundStyle(c.resuelto_at == nil && c.delRevisor ? Tema.cian : .secondary).frame(width: 22, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text([c.delRevisor ? c.nombre : "Vos", c.ancla, fecha(c.created_at), c.version < r.version ? "versión \(c.version)" : nil].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                Text(c.texto).font(.body).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 22) {
                    if let p = c.punto { Button("Ver en el mapa") { verEnElMapa(r, p) } }
                    if c.delRevisor {
                        Button(c.resuelto_at == nil ? "Lo corregí" : "Corregido ✓") { hacer(c.id) { try await revisiones.resolver(sesion, r.id, c.id, c.resuelto_at == nil) } }
                            .foregroundStyle(c.resuelto_at == nil ? Tema.cian : Tema.ok).disabled(ocupado == c.id)
                            .accessibilityHint(c.resuelto_at == nil ? "Lo marca como corregido" : "Lo vuelve a dejar sin corregir")
                    }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian).buttonStyle(.plain).frame(minHeight: c.delRevisor || c.punto != nil ? 40 : 0)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Raya() }
    }

    private func titulo(_ t: String) -> some View { Rotulo(t).padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { Raya() } }
    private func limpio(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func fecha(_ s: String?) -> String? { s.flatMap(Formato.iso).map { Self.dia.string(from: $0) } }
    private static let dia: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires"); f.dateFormat = "dd/MM HH:mm"; return f
    }()

    private func hacer(_ que: String, _ f: @escaping () async throws -> Void) {
        ocupado = que; error = nil
        Task { do { try await f() } catch { self.error = error.localizedDescription }; ocupado = nil }
    }
}

private struct CampoDeNota: View {
    @Binding var texto: String
    let ayuda: String
    var body: some View {
        TextField(ayuda, text: $texto, axis: .vertical).lineLimit(1...6).font(.body).padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.3)).frame(height: 1) }
            .onChange(of: texto) { if texto.count > 500 { texto = String(texto.prefix(500)) } }
    }
}

private struct BotonLleno: View {
    let titulo: String
    let ocupado: Bool
    let hacer: () -> Void
    init(_ t: String, ocupado: Bool, hacer: @escaping () -> Void) { titulo = t; self.ocupado = ocupado; self.hacer = hacer }
    var body: some View {
        Button(action: hacer) {
            Group { if ocupado { ProgressView().tint(Tema.noche) } else { Text(titulo) } }
                .font(.headline).foregroundStyle(Tema.noche).frame(maxWidth: .infinity, minHeight: 50).background(Tema.cian, in: Capsule())
        }
        .buttonStyle(.plain).disabled(ocupado)
    }
}
