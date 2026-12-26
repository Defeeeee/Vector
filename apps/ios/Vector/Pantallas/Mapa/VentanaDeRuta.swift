import SwiftUI

/// La ruta, en una ventana que baja de la barra y deja el mapa a la vista: **Editar** (las burbujas),
/// **NavLog** (la planilla) y **Perfil**. El avión y la altitud van arriba porque las tres dependen de ellos.
struct VentanaDeRuta: View {
    enum Solapa: String, CaseIterable { case editar = "Editar", plan = "Plan", navlog = "NavLog", perfil = "Perfil" }
    @Binding var solapa: Solapa
    let aviones: [Avion]
    let volando: Bool
    let lectura: Lectura?
    let altoMaximo: CGFloat
    let tocar: (PuntoRuta) -> Void
    let cerrar: () -> Void
    let abrir: (MapaView.Hoja) -> Void
    @ObservedObject private var activa = RutaActiva.shared

    private var avion: Avion? { aviones.first { $0.id == activa.avionId } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                ForEach(Solapa.allCases.filter { !(volando && $0 == .plan) }, id: \.self) { s in
                    Button { solapa = s } label: {
                        Text(s.rawValue).font(Tema.mono(14, .semibold)).foregroundStyle(s == solapa ? .white : .secondary)
                            .frame(height: 44)
                            .overlay(alignment: .bottom) { Rectangle().fill(s == solapa ? Tema.cian : .clear).frame(height: 2) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(s == solapa ? .isSelected : [])
                }
                Spacer(minLength: 0)
                if !activa.historia.isEmpty {
                    Button { activa.deshacer() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 16, weight: .semibold)).foregroundStyle(Tema.cian).frame(width: 40, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Deshacer")
                }
                Button(action: cerrar) { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.secondary).frame(width: 36, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Cerrar la ruta")
            }
            .padding(.leading, 18).padding(.trailing, 6)
            .overlay(alignment: .bottom) { linea }
            avionYAltitud
            AltoJusto(maximo: max(120, altoMaximo - 92)) {
                switch solapa {
                case .editar: EditorDeRuta(avion: avion, volando: volando, lectura: lectura, tocar: tocar)
                case .plan: PlanDeLaRuta(avion: avion, abrir: abrir)
                case .navlog: TablaNavLog(avion: avion, volando: volando, lectura: lectura, tocar: tocar)
                case .perfil: PerfilDeLaRuta(volando: volando, lectura: lectura)
                }
            }
        }
        .background(Tema.noche)
        .overlay(alignment: .bottom) { linea }
    }

    private var linea: some View { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5) }

    private var avionYAltitud: some View {
        HStack(spacing: 0) {
            Menu {
                Picker("Avión", selection: $activa.avionId) {
                    Text("Sin elegir").tag(String?.none)
                    ForEach(aviones) { a in Text([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")).tag(Optional(a.id)) }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "airplane").foregroundStyle(.secondary)
                    Text(avion?.registration ?? "Elegí el avión").lineLimit(1)
                    if let v = avion?.cruise_tas_kt, v > 0 { Text("\(Int(v)) kt").foregroundStyle(.secondary) }
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                }
                .font(Tema.mono(14, .semibold))
                .foregroundStyle(avion == nil ? Tema.cian : .white)
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            Spacer(minLength: 8)
            paso("minus", "Bajar 500 pies", -500)
            Text("\(Formato.entero(Int(activa.altitudFt))) ft").font(Tema.mono(15, .semibold)).foregroundStyle(Tema.magenta).frame(minWidth: 84)
                .accessibilityLabel("Altitud de la ruta, \(Int(activa.altitudFt)) pies")
            paso("plus", "Subir 500 pies", 500)
        }
        .padding(.leading, 18).padding(.trailing, 8)
        .overlay(alignment: .bottom) { linea }
    }

    private func paso(_ i: String, _ nombre: String, _ ft: Double) -> some View {
        Button { activa.altitudFt = min(17_500, max(500, activa.altitudFt + ft)) } label: {
            Image(systemName: i).font(.system(size: 15, weight: .bold)).foregroundStyle(Tema.cian).frame(width: 44, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(nombre)
    }
}

/// Alto según lo de adentro, hasta un máximo; de ahí en más se desplaza.
struct AltoJusto<Contenido: View>: View {
    let maximo: CGFloat
    @ViewBuilder var contenido: Contenido
    @State private var alto: CGFloat = 200
    var body: some View {
        ScrollView {
            contenido.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alto = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(maximo, alto))
    }
}

/// Uno al lado del otro y, si no entra, abajo. El último ocupa lo que queda del renglón.
struct EnRenglones: Layout {
    var espacio: CGFloat = 6
    private func ubicar(_ ancho: CGFloat, _ s: Subviews) -> ([CGRect], CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, alto: CGFloat = 0, out: [CGRect] = []
        for v in s {
            let t = v.sizeThatFits(.unspecified)
            let w = min(t.width, ancho)
            if x > 0, x + w > ancho { x = 0; y += alto + espacio; alto = 0 }
            out.append(CGRect(x: x, y: y, width: w, height: t.height))
            x += w + espacio
            alto = max(alto, t.height)
        }
        return (out, y + alto)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 340
        return CGSize(width: w, height: ubicar(w, subviews).1)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, r) in zip(subviews, ubicar(b.width, subviews).0) {
            v.place(at: CGPoint(x: b.minX + r.minX, y: b.minY + r.minY), proposal: ProposedViewSize(r.size))
        }
    }
}

// MARK: - Editar

/// La ruta en burbujas del color de lo que son. Tocar una abre qué hacer con ella; se arrastran para
/// reordenar; y escribir un código (o varios) y un espacio las va sumando.
struct EditorDeRuta: View {
    let avion: Avion?
    let volando: Bool
    let lectura: Lectura?
    let tocar: (PuntoRuta) -> Void
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @State private var texto = ""
    @State private var donde = RutaEditable.Lugar.alFinal
    @State private var abierta: Int?
    @State private var cola: Task<Void, Never>?
    @State private var guardadas: [RutaGuardada] = []
    @State private var pidiendoNombre = false
    @State private var nombre = ""
    @State private var bajando: (Int, Int)?
    @State private var mensaje: (texto: String, mal: Bool)?
    @FocusState private var escribiendo: Bool

    private enum Pieza: Hashable { case parada(Int), campo }

    /// Las burbujas, con el campo donde se va a escribir.
    private var piezas: [Pieza] {
        var p = activa.ruta.paradas.indices.map(Pieza.parada)
        switch donde {
        case .alFinal: p.append(.campo)
        case .antes(let k): p.insert(.campo, at: min(k, p.count))
        case .despues(let k), .enLugarDe(let k): p.insert(.campo, at: min(k + 1, p.count))
        }
        return p
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            EnRenglones {
                ForEach(piezas, id: \.self) { p in
                    switch p {
                    case .parada(let k): burbuja(k)
                    case .campo: campo
                    }
                }
            }
            .padding(.horizontal, 18)
            if texto.count >= 2 { sugerencias }
            if !activa.ruta.sinUbicar.isEmpty {
                Label("No ubiqué \(activa.ruta.sinUbicar.joined(separator: ", ")): no cuenta en la ruta.", systemImage: "mappin.slash")
                    .font(.footnote).foregroundStyle(Tema.mal).padding(.horizontal, 18)
            }
            if activa.ruta.vacia { vacia } else { acciones }
            if let m = mensaje { Text(m.texto).font(.footnote).foregroundStyle(m.mal ? Tema.mal : Tema.ok).padding(.horizontal, 18) }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: activa.ruta.paradas.count) { antes, ahora in if ahora < antes { donde = .alFinal } }
        .task { guardadas = (try? await sesion.rutasGuardadas()) ?? [] }
        .alert("Guardar la ruta", isPresented: $pidiendoNombre) {
            TextField("Nombre", text: $nombre)
            Button("Guardar") { Task { await guardar() } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    // MARK: las burbujas

    private func color(_ p: RutaEditable.Parada) -> Color {
        if p.sinUbicar { return Tema.mal }
        if p.esVia { return Color(white: 0.62) }
        guard let q = p.puntos.first, let l = datos.catalogo.lugar(de: q) else {
            // Un aeródromo de afuera se ubica con la web y no está en el catálogo.
            return p.token.contains("/") ? Color(red: 0.62, green: 0.52, blue: 0.98) : Color(red: 0.36, green: 0.64, blue: 0.98)
        }
        switch l.clase {
        case .aerodromo: return Color(red: 0.36, green: 0.64, blue: 0.98)
        case .radioayuda: return Color(red: 0.36, green: 0.82, blue: 0.72)
        case .vfr: return Color(red: 0.98, green: 0.66, blue: 0.30)
        case .fix: return Color(white: 0.80)
        case .coordenada: return Color(red: 0.62, green: 0.52, blue: 0.98)
        }
    }

    private func nombreDe(_ p: RutaEditable.Parada) -> String { p.esVia || p.sinUbicar ? p.token : p.puntos.first.map(Planilla.nombreCorto) ?? p.token }

    @ViewBuilder
    private func burbuja(_ k: Int) -> some View {
        if activa.ruta.paradas.indices.contains(k) {
            let p = activa.ruta.paradas[k], c = color(p), i = activa.ruta.punto(deParada: k)
            let proxima = volando ? activa.ruta.parada(dePunto: grabador.proximo) : nil
            let ahora = proxima == k, volada = proxima.map { k < $0 } ?? false
            let hueca = p.esVia || p.sinUbicar
            Button { abierta = k } label: {
                Text(nombreDe(p)).font(Tema.mono(15, .semibold))
                    .foregroundStyle(ahora ? .white : hueca ? c : Tema.noche)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(ahora ? Tema.magenta : hueca ? .clear : c, in: Capsule())
                    .overlay { if hueca && !ahora { Capsule().strokeBorder(c, style: .init(lineWidth: 1.5, dash: p.sinUbicar ? [4, 3] : [])) } }
                    .opacity(volada || donde == .enLugarDe(k) ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(nombreDe(p))\(ahora ? ", vas hacia ahí" : volada ? ", ya volado" : "")")
            .accessibilityHint("Abre las opciones")
            .draggable("\(k)") { Text(nombreDe(p)).font(Tema.mono(15, .semibold)).padding(10) }
            .dropDestination(for: String.self) { s, _ in
                guard let de = s.first.flatMap(Int.init), de != k else { return false }
                activa.editar { $0.correrParada(de, k - de) }
                return true
            }
            .popover(isPresented: Binding(get: { abierta == k }, set: { if !$0, abierta == k { abierta = nil } })) {
                opciones(k, p, i).presentationCompactAdaptation(.popover).presentationBackground(Tema.tarjetaAlta).preferredColorScheme(.dark)
            }
        }
    }

    private func opciones(_ k: Int, _ p: RutaEditable.Parada, _ i: Int?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let q = p.puntos.first, !p.esVia {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nombreDe(p)).font(Tema.mono(15, .semibold))
                    if q.nombre != nombreDe(p), !q.nombre.isEmpty { Text(q.nombre).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
                if volando, lectura != nil {
                    opcion("Directo", "arrow.right", Tema.magenta) { activa.directoA(q) }
                    if let i, i > 0, i != grabador.proximo { opcion("Volar este tramo", "arrow.forward.to.line") { grabador.elegirProximo(i) } }
                }
            } else {
                Text(p.esVia ? "Aerovía \(p.token)" : "«\(p.token)» sin ubicar").font(Tema.mono(15, .semibold)).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
            }
            opcion("Insertar antes", "text.insert") { escribir(en: .antes(k)) }
            opcion("Insertar después", "text.append") { escribir(en: .despues(k)) }
            opcion("Reemplazar", "arrow.left.arrow.right") { escribir(en: .enLugarDe(k)) }
            if let q = p.puntos.first, !p.esVia { opcion("Ver qué hay ahí", "info.circle") { tocar(q) } }
            opcion("Quitar", "trash", Tema.mal) { activa.editar { $0.quitarParada(k) } }
        }
        .padding(.bottom, 6)
        .frame(width: 236, alignment: .leading)
    }

    private func opcion(_ t: String, _ i: String, _ c: Color = .white, _ hacer: @escaping () -> Void) -> some View {
        Button { abierta = nil; hacer() } label: {
            HStack(spacing: 12) { Image(systemName: i).frame(width: 22); Text(t); Spacer(minLength: 0) }
                .font(.body).foregroundStyle(c)
                .padding(.horizontal, 16).frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: escribir

    private func escribir(en l: RutaEditable.Lugar) {
        donde = l
        // El popover tiene que irse antes de que el campo pueda tomar el teclado.
        Task { try? await Task.sleep(for: .milliseconds(350)); escribiendo = true }
    }

    private var campo: some View {
        HStack(spacing: 6) {
            TextField(donde == .alFinal ? (activa.ruta.vacia ? "Ej.: SADF UGIMI SAAK" : "Sumar punto") : "Código", text: $texto)
                .font(Tema.mono(15, .semibold))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.done)
                .focused($escribiendo)
                .onSubmit { terminar() }
                .onChange(of: texto) { if texto.hasSuffix(" ") || texto.contains("\n") { sumar(RutaEscrita.tokens(texto)) } }
            if activa.ubicando { ProgressView().controlSize(.mini) }
            if donde != .alFinal {
                Button { donde = .alFinal; texto = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Cancelar")
            }
        }
        .padding(.horizontal, 12)
        .frame(width: activa.ruta.vacia ? 250 : 156, height: 36)
        .overlay { Capsule().strokeBorder(escribiendo ? Tema.cian : Color.white.opacity(0.25), lineWidth: escribiendo ? 1.5 : 1) }
    }

    /// Con "Listo": lo escrito o, si no es un código, lo primero que se encontró por nombre.
    private func terminar() {
        let t = RutaEscrita.tokens(texto)
        guard !t.isEmpty else { return }
        if t.count == 1, datos.catalogo.punto(t[0]) == nil, !RutaEscrita.esAerovia(t[0]), let l = datos.catalogo.buscar(texto).first {
            sumar([datos.catalogo.puntoDeRuta(l).codigo])
        } else { sumar(t) }
        escribiendo = true
    }

    private func sumar(_ t: [String]) {
        texto = ""
        guard !t.isEmpty else { return }
        let ahi = donde
        switch donde {
        case .alFinal: break
        case .antes(let k): donde = .antes(k + t.count)
        case .despues(let k): donde = .despues(k + t.count)
        case .enLugarDe: donde = .alFinal
        }
        // En fila: ubicar uno con la red puede tardar, y el siguiente se suma a la ruta que quede.
        let anterior = cola
        cola = Task {
            await anterior?.value
            await activa.escribir(activa.ruta.texto(con: t, en: ahi))
        }
    }

    private var sugerencias: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 20) {
                ForEach(datos.catalogo.buscar(texto, 10)) { l in
                    Button { sumar([datos.catalogo.puntoDeRuta(l).codigo]) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(l.codigo).font(Tema.mono(15, .semibold)).foregroundStyle(Tema.cian)
                            Text(l.nombre).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 150, alignment: .leading)
                        }
                        .frame(height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    // MARK: sin ruta, y qué hacer con ella

    private var vacia: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Escribí los puntos con espacios, o tocalos en el mapa.").font(.footnote).foregroundStyle(.secondary).padding(.bottom, guardadas.isEmpty ? 0 : 14)
            if !guardadas.isEmpty { Rotulo("Tus rutas") }
            ForEach(guardadas.prefix(5)) { g in
                Button {
                    if let a = g.aircraft_id { activa.avionId = a }
                    Task { await activa.escribir(g.ruta) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.nombre).font(.subheadline.weight(.semibold))
                        Text(g.ruta).font(Tema.mono(12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
    }

    private var acciones: some View {
        HStack(spacing: 0) {
            if !volando { accion("Invertir", "arrow.left.arrow.right") { activa.editar { $0.invertir() } } }
            accion("Guardar", "star") {
                let p = activa.puntos
                nombre = p.count > 1 ? "\(Planilla.nombreCorto(p[0]))–\(Planilla.nombreCorto(p.last!))" : activa.ruta.texto
                pidiendoNombre = true
            }
            if let cartas = datos.datos?.cartas {
                accion(bajando.map { "\($0.0) de \($0.1)" } ?? "Sin señal", "arrow.down.circle") { Task { await bajar(cartas) } }
                    .disabled(bajando != nil || activa.puntos.count < 2)
                    .accessibilityHint("Guarda las cartas y el terreno de la ruta para volar sin señal")
            }
            accion("Borrar", "trash", Tema.mal) { activa.borrar(); donde = .alFinal }
        }
        .padding(.horizontal, 8)
    }

    private func accion(_ t: String, _ i: String, _ c: Color = .white, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            VStack(spacing: 4) {
                Image(systemName: i).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                Text(t).font(.caption.weight(.semibold)).lineLimit(1)
            }
            .foregroundStyle(c)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func guardar() async {
        do {
            try await sesion.guardarRuta(nombre: nombre, ruta: activa.ruta.texto, avionId: activa.avionId)
            mensaje = ("Ruta guardada.", false)
        } catch { mensaje = (error.localizedDescription, true) }
    }

    private func bajar(_ cartas: DatosVuelo.Cartas) async {
        let puntos = activa.puntos
        bajando = (0, 1)
        let (listas, total) = await CapaCarta.guardarParaVolar(cartas, puntos.map(\.punto)) { n, t in bajando = (n, t) }
        // El terreno se guarda al leerlo.
        let terreno = await CorteDeRuta.armar(puntos, espacios: [])?.terrenoCompleto == true
        bajando = nil
        mensaje = listas == total
            ? (terreno ? "Listo para volar sin señal: las cartas y el terreno de la ruta." : "Están las cartas. Falta el terreno de algún tramo.", !terreno)
            : ("Faltaron \(total - listas) de \(total) partes de las cartas. Probá de nuevo con mejor señal.", true)
    }
}

// MARK: - NavLog

/// Un renglón por punto: rumbo, distancia, tiempo, hora y litros. En vuelo, desde donde estás y con tu GS;
/// el tramo que estás volando va en magenta.
struct TablaNavLog: View {
    let avion: Avion?
    let volando: Bool
    let lectura: Lectura?
    let tocar: (PuntoRuta) -> Void
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var prep = Preparacion.shared
    private var plan: Preparado? { prep.vigente(prep.entrada(activa)) }
    @ObservedObject private var datos = DatosParaVolar.shared
    @AppStorage("vector.ruta.noche") private var noche = false

    var body: some View {
        let puntos = activa.puntos
        if puntos.count < 2 {
            Text("Con dos puntos en la ruta ves acá el rumbo, la distancia, el tiempo y el combustible de cada tramo.")
                .font(.footnote).foregroundStyle(.secondary).padding(18).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let tramos = Planilla.tramos(puntos, avion: avion, vientos: volando ? nil : activa.vientos, catalogo: datos.catalogo)
            let vuelo = enVuelo(puntos)
            let filas = NavLog.filas(tramos.map { ($0.nm, $0.minutos) }, vuelo: vuelo?.dato)
            let consumo = avion?.fuel_burn_lph ?? 0
            let total = NavLog.total(filas)
            VStack(spacing: 0) {
                renglon(["PUNTO", "RUMBO", "NM", "ETE", vuelo == nil ? "ACUM." : "ETA", "L"], Tema.mono(10, .semibold), .secondary, alto: 28)
                ForEach(Array(filas.enumerated()), id: \.offset) { i, f in
                    let t = i > 0 ? tramos[i - 1] : nil
                    let rumbo = f.estado == .activo ? vuelo!.rumbo : t.map { Planilla.rumbo($0.derrota) + ($0.magnetico ? "" : "V") }
                    Button { tocar(puntos[i]) } label: {
                        renglon([Planilla.nombreCorto(puntos[i]),
                                 f.nm == nil ? "" : rumbo ?? "",
                                 f.nm.map(Aviso.nmCorto) ?? "",
                                 f.nm == nil ? "" : f.minutos.map(ResumenDeRuta.reloj) ?? "—",
                                 f.nm == nil ? "" : f.acumuladoMin.map { vuelo == nil ? ResumenDeRuta.reloj($0) : Hora.argentina(Date.now.addingTimeInterval($0 * 60)) } ?? "—",
                                 f.nm == nil ? "" : consumo > 0 ? f.minutos.map { litros($0 / 60 * consumo) } ?? "—" : "—"],
                                Tema.mono(14, .semibold), f.estado == .activo ? .white : f.estado == .volado ? Color.white.opacity(0.4) : .white,
                                detalle: vuelo == nil ? t.flatMap(detalle) : nil)
                            .background(f.estado == .activo ? Tema.magenta.opacity(0.28) : .clear)
                            .overlay(alignment: .leading) { if f.estado == .activo { Rectangle().fill(Tema.magenta).frame(width: 4) } }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                renglon([vuelo == nil ? "TOTAL" : "FALTA", "", Aviso.nmCorto(total.nm), total.minutos.map(ResumenDeRuta.reloj) ?? "—", "",
                         consumo > 0 ? total.minutos.map { litros($0 / 60 * consumo) } ?? "—" : "—"], Tema.mono(14, .semibold), Tema.cian)
                pie(total.minutos.map { $0 / 60 * consumo }, consumo)
            }
            .padding(.bottom, 14)
        }
    }

    private func litros(_ l: Double) -> String { l < 10 ? Formato.horas(l) : "\(Int(l.rounded(.up)))" }

    private func detalle(_ t: TramoRuta) -> String? {
        t.viento.map { v in "\(Planilla.rumbo(v.direccion))/\(Int(v.velocidad.rounded()))" + (t.gsKt.map { "  GS \(Int($0.rounded()))" } ?? "") }
    }

    private func enVuelo(_ puntos: [PuntoRuta]) -> (dato: NavLog.Vuelo, rumbo: String)? {
        guard volando, let l = lectura, puntos.indices.contains(grabador.proximo) else { return nil }
        let p = Punto(lat: l.lat, lon: l.lon), h = Ruta.hacia(p, puntos[grabador.proximo].punto, l.gsKt)
        let v = datos.catalogo.variacionW(cerca: p)
        return (.init(proximo: grabador.proximo, alProximoNm: h.distanciaNm, gsKt: l.gsKt),
                Planilla.rumbo(v.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT) + (v == nil ? "V" : ""))
    }

    private func renglon(_ c: [String], _ letra: Font, _ color: Color, alto: CGFloat = 46, detalle: String? = nil) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(c[0])
                if let detalle { Text(detalle).font(Tema.mono(10)).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(c[1]).frame(width: 52, alignment: .trailing)
            Text(c[2]).frame(width: 50, alignment: .trailing)
            Text(c[3]).frame(width: 48, alignment: .trailing)
            Text(c[4]).frame(width: 54, alignment: .trailing)
            Text(c[5]).frame(width: 42, alignment: .trailing)
        }
        .font(letra).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 18)
        .frame(minHeight: alto)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
    }

    @ViewBuilder
    private func pie(_ vuelo: Double?, _ consumo: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if avion == nil { Text(volando ? "Elegí el avión para ver el combustible." : "Elegí el avión para ver el tiempo y el combustible.") }
            else if (avion?.cruise_tas_kt ?? 0) == 0 { Text("Cargá la velocidad de crucero del avión en el Hangar para ver el tiempo y el combustible.") }
            else if !volando { Text(activa.vientos == nil ? "Sin viento." : "Con el viento pronosticado (Open-Meteo) saliendo a las \(Hora.argentina(HoraDeSalida.efectiva(activa.salida, ahora: .now))), a esa altitud y sin contar el ascenso.") }
            if !volando, let c = plan?.combustible {
                // El del plan: con el ascenso, la alternativa y la reserva de la hora en que se vuela.
                HStack {
                    Text("Mínimo para salir").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    Text("\(Int(c.minimoL.rounded(.up))) L").font(Tema.numero(20)).foregroundStyle(.white)
                }
                Text("Vuelo \(Int(c.vueloL.rounded(.up))) L con el ascenso\(c.alternativaL.map { ", alternativa \(Int($0.rounded(.up)))" } ?? "") y \(Int(c.reservaMin)) min de reserva (RAAC 91.151). Sin rodaje ni demoras: es el mínimo, no lo recomendable.")
                if let t = c.tanqueL, c.minimoL > t {
                    Label("Es más de lo que entra en el avión (\(Int(t)) L).", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal)
                }
            } else if !volando, consumo > 0, let vuelo, let r = datos.datos?.reservaVfr {
                let min = noche ? r.nocturnoMin : r.diurnoMin, reserva = min / 60 * consumo, minimo = vuelo + reserva
                HStack {
                    Text("Mínimo para salir").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    Text("\(Int(minimo.rounded(.up))) L").font(Tema.numero(20)).foregroundStyle(.white)
                }
                Toggle("De noche", isOn: $noche).tint(Tema.cian).font(.subheadline).foregroundStyle(.white)
                Text("El vuelo más \(Int(min)) min de reserva (\(r.fuente)). Sin rodaje, ascenso, alternativa ni demoras: es el mínimo, no lo recomendable.")
                if let c = avion?.fuel_capacity_l, c > 0, minimo > c {
                    Label("Es más de lo que entra en el avión (\(Int(c)) L).", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal)
                }
            }
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 18).padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Perfil

struct PerfilDeLaRuta: View {
    let volando: Bool
    let lectura: Lectura?
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @State private var corte: CorteDeRuta?
    @State private var cortando = true

    var body: some View {
        let puntos = activa.puntos
        Group {
            if puntos.count < 2 { Text("Con dos puntos en la ruta ves acá el terreno y los espacios aéreos de costado.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
            else if let corte { PerfilVertical(corte: corte, altitudFt: activa.altitudFt, avion: volando ? lectura : nil, ruta: puntos) }
            else if cortando { ProgressView("Leyendo el terreno…").frame(maxWidth: .infinity, minHeight: 190) }
            else { Text("Esta ruta no tiene perfil.").foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .task(id: puntos) {
            guard puntos.count > 1 else { corte = nil; return }
            // Arrastrando un punto la ruta cambia seguido: se corta cuando se queda quieta.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            cortando = true
            let c = await CorteDeRuta.armar(puntos, espacios: datos.datos?.espacios ?? [])
            if !Task.isCancelled { corte = c; cortando = false }
        }
    }
}
