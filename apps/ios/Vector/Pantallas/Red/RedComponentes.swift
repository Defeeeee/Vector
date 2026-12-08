import MapKit
import PhotosUI
import SwiftUI

/// Las piezas de la red que se repiten (el avatar, una publicación, los comentarios, el perfil de un
/// piloto, buscar y publicar). Todo lo que dicen viene escrito de `/api/app/red` (`lib/red-app.ts`).

// MARK: - Avatar

struct AvatarPiloto: View {
    let autor: AutorRed
    var tam: CGFloat = 40

    var body: some View {
        Group {
            if let s = autor.avatarUrl, let url = URL(string: s) {
                AsyncImage(url: url) { fase in
                    if let img = fase.image { img.resizable().scaledToFill() } else { iniciales }
                }
            } else {
                iniciales
            }
        }
        .frame(width: tam, height: tam)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var iniciales: some View {
        Text(autor.iniciales)
            .font(.system(size: tam * 0.38, weight: .semibold))
            .foregroundStyle(Tema.noche)
            .frame(width: tam, height: tam)
            .background(Tema.cian.gradient, in: Circle())
    }
}

/// El nombre, el @ y la licencia en una línea, como `FilaPiloto` de la web.
struct NombrePiloto: View {
    let autor: AutorRed
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(autor.nombre).font(.body.weight(.semibold)).lineLimit(1)
            Text(["@\(autor.handle)", autor.licencia].compactMap { $0 }.joined(separator: " · "))
                .font(Tema.mono(12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

// MARK: - Una publicación

/// Una publicación del feed o de un perfil. Es dueña de su aplauso, como la tarjeta de la web: se marca
/// al instante y se deshace si falla.
struct PublicacionView: View {
    @EnvironmentObject var sesion: Sesion
    @State var p: PublicacionRed
    /// Si tocar al autor abre su perfil (no, adentro de su propio perfil).
    var abrirAutor = true
    var alBorrar: (String) -> Void = { _ in }
    @State private var comentando = false
    @State private var confirmarBorrar = false
    @State private var falla: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if abrirAutor {
                    NavigationLink { PerfilPilotoView(handle: p.autor.handle) } label: { cabecera }.tint(.primary)
                } else {
                    cabecera
                }
                Spacer(minLength: 0)
                if p.esMia {
                    Menu {
                        Button("Borrar la publicación", systemImage: "trash", role: .destructive) { confirmarBorrar = true }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 32, height: 32)
                    }
                    .tint(.secondary)
                }
            }
            if let t = p.texto { Text(t).font(.body).fixedSize(horizontal: false, vertical: true) }
            if !p.fotos.isEmpty { FotosPublicacion(fotos: p.fotos) }
            if let v = p.vuelo { ChipVueloRed(vuelo: v) }
            HStack(spacing: 22) {
                Button { Task { await aplaudir() } } label: {
                    Label("\(p.aplausos)", systemImage: p.aplaudida ? "hands.clap.fill" : "hands.clap")
                        .foregroundStyle(p.aplaudida ? Tema.cian : .secondary)
                }
                .accessibilityLabel(p.aplaudida ? "Sacar el aplauso, \(p.aplausos)" : "Aplaudir, \(p.aplausos)")
                Button { comentando = true } label: {
                    Label("\(p.comentarios)", systemImage: "bubble.left").foregroundStyle(.secondary)
                }
                .accessibilityLabel("Comentarios, \(p.comentarios)")
                Spacer()
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.plain)
            if let falla { Text(falla).font(.footnote).foregroundStyle(Tema.mal) }
        }
        .padding(.vertical, 16)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
        .sheet(isPresented: $comentando) {
            NavigationStack {
                ComentariosView(publicacionId: p.id) { delta in p.comentarios = max(0, p.comentarios + delta) }
            }
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog("¿Borrar la publicación?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { Task { await borrar() } }
        } message: { Text("Se borra con sus fotos y sus comentarios.") }
    }

    private var cabecera: some View {
        HStack(spacing: 10) {
            AvatarPiloto(autor: p.autor)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.autor.nombre).font(.body.weight(.semibold)).lineLimit(1)
                Text("@\(p.autor.handle) · \(p.fecha)").font(Tema.mono(12)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func aplaudir() async {
        let antes = p
        let poner = !p.aplaudida
        p.aplaudida = poner
        p.aplausos += poner ? 1 : -1
        falla = nil
        do {
            let (n, mia) = try await sesion.aplaudir(p.id, poner)
            p.aplausos = n
            p.aplaudida = mia
        } catch {
            p = antes
            falla = error.localizedDescription
        }
    }

    private func borrar() async {
        do {
            try await sesion.borrarPublicacion(p.id)
            alBorrar(p.id)
        } catch {
            falla = error.localizedDescription
        }
    }
}

/// Las fotos con su proporción: una sola a lo ancho; varias, en una grilla de dos.
struct FotosPublicacion: View {
    let fotos: [FotoRed]
    var body: some View {
        if fotos.count == 1, let f = fotos.first {
            foto(f).aspectRatio(max(0.5, min(2, f.ancho / max(f.alto, 1))), contentMode: .fit)
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                ForEach(fotos, id: \.url) { f in foto(f).aspectRatio(1, contentMode: .fit) }
            }
        }
    }

    private func foto(_ f: FotoRed) -> some View {
        Rectangle().fill(Tema.tarjeta)
            .overlay {
                AsyncImage(url: URL(string: f.url)) { fase in
                    switch fase {
                    case .success(let img): img.resizable().scaledToFill()
                    case .failure: Image(systemName: "photo").foregroundStyle(.secondary)
                    default: ProgressView()
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel("Foto")
    }
}

/// El vuelo adjunto: la ruta en mono, los datos que prendió el autor y, si se ubica, un mapa chico.
struct ChipVueloRed: View {
    let vuelo: VueloRed

    private var linea: [CLLocationCoordinate2D] {
        let r = vuelo.recorrido.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
        return r.count >= 2 ? r : vuelo.puntos.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !vuelo.puntos.isEmpty || vuelo.recorrido.count >= 2 {
                Map(initialPosition: .automatic, interactionModes: []) {
                    if linea.count >= 2 { MapPolyline(coordinates: linea).stroke(Tema.cian, lineWidth: 3) }
                    ForEach(vuelo.puntos, id: \.self) { p in
                        Annotation(p.codigo, coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)) {
                            Circle().fill(Tema.cian).frame(width: 8, height: 8)
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                .frame(height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .allowsHitTesting(false)
            }
            HStack(spacing: 8) {
                Image(systemName: "airplane").foregroundStyle(Tema.cian)
                if let r = vuelo.ruta { Text(r).font(Tema.mono(13, .semibold)) }
                if let d = vuelo.datos { Text(d).font(Tema.mono(12)).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }
}

// MARK: - Comentarios

struct ComentariosView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    let publicacionId: String
    /// +1 al comentar, −1 al borrar: el contador de la tarjeta.
    var alCambiar: (Int) -> Void
    @State private var lista: [ComentarioRed]?
    @State private var error: String?
    @State private var texto = ""
    @State private var mandando = false

    var body: some View {
        List {
            if let lista {
                if lista.isEmpty {
                    Text("Todavía no hay comentarios. Sé el primero.").foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
                ForEach(lista) { c in
                    HStack(alignment: .top, spacing: 10) {
                        AvatarPiloto(autor: c.autor, tam: 32)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(c.autor.nombre) · \(c.fecha)").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            Text(c.texto).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .swipeActions {
                        if c.puedeBorrar {
                            Button("Borrar", role: .destructive) { Task { await borrar(c) } }
                        }
                    }
                }
            } else if let error {
                ContentUnavailableView {
                    Label("No se pudieron cargar los comentarios", systemImage: "wifi.exclamationmark")
                } description: { Text(error) } actions: {
                    Button("Reintentar") { Task { await cargar() } }
                }
                .listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Comentarios")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { cerrar() } } }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                TextField("Escribí un comentario", text: $texto, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Tema.tarjeta, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Button { Task { await mandar() } } label: {
                    if mandando { ProgressView() } else { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                }
                .disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || texto.count > 500 || mandando)
                .accessibilityLabel("Comentar")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Tema.noche)
        }
        .task { await cargar() }
    }

    private func cargar() async {
        do { lista = try await sesion.comentarios(publicacionId); error = nil } catch { self.error = error.localizedDescription }
    }

    private func mandar() async {
        mandando = true
        defer { mandando = false }
        do {
            let c = try await sesion.comentar(publicacionId, texto.trimmingCharacters(in: .whitespacesAndNewlines))
            lista = (lista ?? []) + [c]
            texto = ""
            alCambiar(1)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrar(_ c: ComentarioRed) async {
        do {
            try await sesion.borrarComentario(c.id)
            lista?.removeAll { $0.id == c.id }
            alCambiar(-1)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Las horas de un perfil

/// El total grande y los cuatro parciales: las únicas horas que salen de una cuenta.
struct HorasPerfil: View {
    let horas: HorasPublicas
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Formato.horas(horas.total)).font(Tema.numero(40))
                Text("h totales").font(.subheadline).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 12) {
                dato("PIC", horas.pic)
                dato("Travesía", horas.travesia)
                dato("Noche", horas.noche)
                dato("Instrumentos", horas.instrumentos)
            }
        }
    }

    private func dato(_ rotulo: String, _ h: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rotulo.uppercased()).font(Tema.mono(10, .semibold)).tracking(1).foregroundStyle(.secondary)
            Text("\(Formato.horas(h)) h").font(Tema.numero(19, .semibold))
        }
    }
}

/// Seguidores y seguidos.
struct ContadoresPerfil: View {
    let seguidores: Int
    let siguiendo: Int
    var body: some View {
        HStack(spacing: 18) {
            contador(seguidores, seguidores == 1 ? "seguidor" : "seguidores")
            contador(siguiendo, "siguiendo")
        }
    }
    private func contador(_ n: Int, _ rotulo: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(Formato.entero(n)).font(Tema.numero(17))
            Text(rotulo).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

// MARK: - El botón de seguir

/// Lo que dice y hace lo decide la web (`botonSeguir`); acá se toca, se confirma si hace falta y se
/// vuelve a pedir el perfil.
struct BotonSeguirView: View {
    @EnvironmentObject var sesion: Sesion
    let handle: String
    let boton: BotonSeguir
    var compacto = false
    var alCambiar: () async -> Void
    @State private var trabajando = false
    @State private var confirmar = false
    @State private var falla: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if boton.confirmar != nil { confirmar = true } else { Task { await tocar() } }
            } label: {
                HStack(spacing: 6) {
                    if trabajando { ProgressView().controlSize(.small) }
                    Text(boton.texto)
                }
                .font((compacto ? Font.footnote : .subheadline).weight(.semibold))
                .padding(.horizontal, compacto ? 12 : 18).padding(.vertical, compacto ? 7 : 10)
                .foregroundStyle(boton.principal ? Tema.noche : .primary)
                .background(boton.principal ? AnyShapeStyle(Tema.cian) : AnyShapeStyle(Color.clear), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(boton.principal ? 0 : 0.2), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(trabajando)
            if let falla { Text(falla).font(.caption).foregroundStyle(Tema.mal) }
        }
        .confirmationDialog(boton.confirmar ?? "", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Dejar de seguir", role: .destructive) { Task { await tocar() } }
        }
    }

    private func tocar() async {
        trabajando = true
        falla = nil
        defer { trabajando = false }
        do {
            _ = try await sesion.seguir(handle, boton.accion)
            await alCambiar()
        } catch {
            falla = error.localizedDescription
        }
    }
}

// MARK: - El perfil de un piloto

struct PerfilPilotoView: View {
    @EnvironmentObject var sesion: Sesion
    let handle: String
    @State private var datos: PilotoConPublicaciones?
    @State private var publicaciones: [PublicacionRed] = []
    @State private var siguiente: String?
    @State private var error: String?
    @State private var cargandoMas = false

    var body: some View {
        ScrollView {
            if let d = datos {
                VStack(alignment: .leading, spacing: 0) {
                    cabecera(d.perfil)
                    if let h = d.perfil.horas {
                        Tarjeta(titulo: "Horas") { HorasPerfil(horas: h) }
                    } else if let p = d.perfil.privado {
                        Tarjeta(titulo: p.titulo) {
                            Label(p.mensaje, systemImage: "lock.fill").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if d.perfil.horas != nil {
                        Rotulo("Publicaciones").padding(.top, 24).padding(.bottom, 4)
                        if !d.publicacionesDisponibles {
                            Text("No pudimos cargar las publicaciones.").font(.callout).foregroundStyle(Tema.aviso).padding(.vertical, 12)
                        } else if publicaciones.isEmpty {
                            Text(d.perfil.relacion == "propio" ? "Todavía no publicaste nada." : "Todavía no publicó nada.")
                                .font(.callout).foregroundStyle(.secondary).padding(.vertical, 12)
                        }
                        ForEach(publicaciones) { p in
                            PublicacionView(p: p, abrirAutor: false) { id in publicaciones.removeAll { $0.id == id } }.id(p.id)
                        }
                        if let s = siguiente { BotonVerMas(cargando: cargandoMas) { await mas(s) } }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            } else if let error {
                ContentUnavailableView {
                    Label("No se pudo abrir el perfil", systemImage: "person.crop.circle.badge.questionmark")
                } description: { Text(error) } actions: {
                    Button("Reintentar") { Task { await cargar() } }.buttonStyle(.borderedProminent)
                }
                .padding(.top, 80)
            } else {
                ProgressView().controlSize(.large).padding(.top, 120)
            }
        }
        .background(Tema.noche)
        .navigationTitle("@\(handle)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let l = datos?.perfil.link, let url = URL(string: l) {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Compartir el perfil")
                }
            }
        }
        .refreshable { await cargar() }
        .task { if datos == nil { await cargar() } }
    }

    private func cabecera(_ p: PerfilRed) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                AvatarPiloto(autor: p.autor, tam: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.nombre).font(Tema.display(24))
                    Text(["@\(p.handle)", p.licencia, p.visibilidad == "privado" ? "privado" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(Tema.mono(12)).foregroundStyle(.secondary)
                }
            }
            if let b = p.bio { Text(b).font(.callout) }
            ContadoresPerfil(seguidores: p.seguidores, siguiendo: p.siguiendo)
            if let b = p.boton {
                BotonSeguirView(handle: p.handle, boton: b) { await cargar() }.id(b)
            } else if p.relacion != "propio" {
                Text("Para seguir pilotos, elegí tu @ en la web.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 16)
    }

    private func cargar() async {
        do {
            let d = try await sesion.pilotoRed(handle)
            datos = d
            publicaciones = d.publicaciones
            siguiente = d.siguiente
            error = nil
        } catch {
            if datos == nil { self.error = error.localizedDescription }
        }
    }

    private func mas(_ cursor: String) async {
        cargandoMas = true
        defer { cargandoMas = false }
        if let pag = try? await sesion.masDelPiloto(handle, antes: cursor) {
            publicaciones += pag.publicaciones.filter { n in !publicaciones.contains { $0.id == n.id } }
            siguiente = pag.siguiente
        }
    }
}

struct BotonVerMas: View {
    let cargando: Bool
    let accion: () async -> Void
    var body: some View {
        Button { Task { await accion() } } label: {
            HStack { if cargando { ProgressView().controlSize(.small) }; Text("Ver más") }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 14)
        }
        .disabled(cargando)
    }
}

// MARK: - Buscar pilotos

struct BuscarPilotosView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var q = ""
    @State private var resultados: [PilotoRed]?
    @State private var error: String?

    var body: some View {
        List {
            if q.trimmingCharacters(in: .whitespaces).count < 2 {
                Text("Buscá por @ o por nombre, desde dos letras.").foregroundStyle(.secondary).listRowBackground(Color.clear)
            } else if let error {
                Label(error, systemImage: "wifi.exclamationmark").foregroundStyle(Tema.aviso).listRowBackground(Color.clear)
            } else if let resultados {
                if resultados.isEmpty {
                    ContentUnavailableView.search(text: q).listRowBackground(Color.clear)
                }
                ForEach(resultados) { p in
                    HStack(spacing: 12) {
                        NavigationLink { PerfilPilotoView(handle: p.handle) } label: {
                            HStack(spacing: 12) { AvatarPiloto(autor: p.autor); NombrePiloto(autor: p.autor) }
                        }
                        if let b = p.boton {
                            BotonSeguirView(handle: p.handle, boton: b, compacto: true) { await buscar() }.id(b)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Buscar pilotos")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "@ o nombre")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task(id: q) {
            // Espera a que se deje de tipear.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await buscar()
        }
    }

    private func buscar() async {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { resultados = nil; return }
        do { resultados = try await sesion.buscarPilotos(t); error = nil } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Publicar

/// Texto y hasta cuatro fotos. Lo ven los pilotos que pueden ver tu perfil. Adjuntar un vuelo de la
/// bitácora queda para la web: de la bitácora no sale nada que el piloto no elija (invariante 14).
struct PublicarView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    var alPublicar: (PublicacionRed) -> Void
    @State private var texto = ""
    @State private var elegidas: [PhotosPickerItem] = []
    @State private var fotos: [(id: UUID, datos: Data, vista: UIImage)] = []
    @State private var procesando = false
    @State private var publicando = false
    @State private var falla: String?

    private static let textoMax = 1000
    private static let fotosMax = 4
    private var puede: Bool {
        (!texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !fotos.isEmpty) && texto.count <= Self.textoMax && !publicando && !procesando
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("¿Cómo estuvo el vuelo?", text: $texto, axis: .vertical)
                    .lineLimit(4...12)
                    .font(.body)
                    .padding(14)
                    .background(Tema.tarjeta, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                HStack {
                    Spacer()
                    Text("\(texto.count)/\(Self.textoMax)").font(Tema.mono(11)).foregroundStyle(texto.count > Self.textoMax ? Tema.mal : .secondary)
                }
                if !fotos.isEmpty || procesando {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(fotos, id: \.id) { f in
                            Image(uiImage: f.vista).resizable().scaledToFill()
                                .frame(minHeight: 140, maxHeight: 140).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(alignment: .topTrailing) {
                                    Button { fotos.removeAll { $0.id == f.id } } label: {
                                        Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                                    }
                                    .padding(6)
                                    .accessibilityLabel("Sacar la foto")
                                }
                        }
                        if procesando { ProgressView().frame(height: 140) }
                    }
                }
                PhotosPicker(selection: $elegidas, maxSelectionCount: max(1, Self.fotosMax - fotos.count), matching: .images) {
                    Label(fotos.isEmpty ? "Sumar fotos" : "Sumar otra foto", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                }
                .disabled(fotos.count >= Self.fotosMax || procesando)
                Text("Lo ven los pilotos que pueden ver tu perfil. Las fotos se suben sin la ubicación.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let falla { Text(falla).font(.footnote).foregroundStyle(Tema.mal) }
            }
            .padding(20)
        }
        .background(Tema.noche)
        .navigationTitle("Publicar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() }.disabled(publicando) }
            ToolbarItem(placement: .confirmationAction) {
                if publicando { ProgressView() } else { Button("Publicar") { Task { await publicar() } }.disabled(!puede) }
            }
        }
        .interactiveDismissDisabled(publicando)
        .onChange(of: elegidas) { Task { await sumar() } }
    }

    /// De a una, achicadas en segundo plano: decodificar cuatro fotos de 12 MP a la vez gasta mucha memoria.
    private func sumar() async {
        guard !elegidas.isEmpty else { return }
        let items = elegidas
        elegidas = []
        procesando = true
        defer { procesando = false }
        for item in items where fotos.count < Self.fotosMax {
            guard let crudo = try? await item.loadTransferable(type: Data.self) else { falla = "No se pudo leer una de las fotos."; continue }
            let chica = await Task.detached(priority: .userInitiated) { Sesion.fotoParaSubir(crudo) }.value
            guard let chica, let vista = UIImage(data: chica) else { falla = "No se pudo procesar una de las fotos."; continue }
            fotos.append((UUID(), chica, vista))
        }
    }

    private func publicar() async {
        publicando = true
        falla = nil
        defer { publicando = false }
        do {
            let p = try await sesion.publicar(texto: texto, fotos: fotos.map(\.datos))
            alPublicar(p)
            cerrar()
        } catch {
            falla = error.localizedDescription
        }
    }
}
