import SwiftUI

// Las bandas de borde a borde del Mapa: la ruta arriba y lo de ahora abajo.

/// Arriba: la ruta en puntos que se tocan. En vuelo, primero hacia dónde vas.
struct BandaDeArriba: View {
    let volando: Bool
    let lectura: Lectura?
    let avion: Avion?
    let abrir: (MapaView.Hoja) -> Void
    let tocar: (PuntoRuta) -> Void
    @ObservedObject private var activa = RutaActiva.shared

    var body: some View {
        VStack(spacing: 0) {
            if volando { ProximoPunto(abrir: { abrir(.ruta) }) }
            HStack(spacing: 0) {
                if activa.ruta.vacia {
                    Button { abrir(.buscar) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Tema.cian)
                            Text(volando ? "¿A dónde vas?" : "Buscá un punto o escribí la ruta").foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 18)
                        .frame(height: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    CintaDeRuta(volando: volando, tocar: tocar)
                    if !activa.historia.isEmpty {
                        icono("arrow.uturn.backward", "Deshacer") { activa.deshacer() }
                    }
                    icono("plus", "Sumar un punto") { abrir(.buscar) }
                }
            }
            if !activa.ruta.sinUbicar.isEmpty {
                BandaDeVuelo(icono: "mappin.slash", texto: "No ubiqué \(activa.ruta.sinUbicar.joined(separator: ", ")).", color: Tema.aviso)
            }
        }
    }

    private func icono(_ i: String, _ nombre: String, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            Image(systemName: i).font(.system(size: 17, weight: .semibold)).foregroundStyle(Tema.cian).frame(width: 46, height: volando ? 44 : 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nombre)
    }
}

/// La ruta en una línea, con el punto al que vas en cian. Tocar uno muestra qué hay ahí.
struct CintaDeRuta: View {
    let volando: Bool
    let tocar: (PuntoRuta) -> Void
    @ObservedObject private var activa = RutaActiva.shared
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        let puntos = activa.puntos
        ScrollViewReader { lector in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(puntos.enumerated()), id: \.offset) { i, p in
                        if i > 0 { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary) }
                        Button { tocar(p) } label: {
                            Text(Planilla.nombreCorto(p))
                                .font(Tema.mono(16, .semibold))
                                .foregroundStyle(volando && i == grabador.proximo ? Tema.cian : volando && i < grabador.proximo ? .secondary : .primary)
                                .padding(.horizontal, 8)
                                .frame(height: volando ? 44 : 52)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(i)
                    }
                }
                .padding(.horizontal, 10)
            }
            .onChange(of: grabador.proximo) { withAnimation { lector.scrollTo(grabador.proximo, anchor: .center) } }
        }
    }
}

/// Un aviso de borde a borde, con la letra de la app.
struct BandaDeVuelo: View {
    let icono: String
    let texto: String
    let color: Color
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icono)
            Text(texto).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(color.opacity(0.14))
    }
}

/// Hacia dónde vas: el próximo punto con distancia, rumbo, tiempo y la hora de llegada.
struct ProximoPunto: View {
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var datos = DatosParaVolar.shared
    let abrir: () -> Void

    var body: some View {
        if let p = grabador.puntoProximo, let l = grabador.ultima {
            let h = Ruta.hacia(Punto(lat: l.lat, lon: l.lon), p.punto, l.gsKt)
            let v = datos.catalogo.variacionW(cerca: Punto(lat: l.lat, lon: l.lon))
            Button(action: abrir) {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 22, weight: .bold))
                        .rotationEffect(.degrees(h.rumboT - (l.rumbo ?? h.rumboT)))
                        .foregroundStyle(Tema.cian)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Planilla.nombreCorto(p)).font(Tema.display(22)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(p.nombre).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    dato(Aviso.nmCorto(h.distanciaNm), "NM")
                    dato(Planilla.rumbo(v.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT), v == nil ? "verd." : "mag.")
                    if let ete = h.eteMin { dato(Hora.argentina(Date.now.addingTimeInterval(ete * 60)), Ruta.duracionCorta(ete)) }
                }
                .padding(.horizontal, 18)
                .frame(height: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
        }
    }

    private func dato(_ v: String, _ u: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(v).font(Tema.numero(20)).lineLimit(1)
            Text(u).font(.caption2).foregroundStyle(.secondary)
        }
        .fixedSize()
    }
}

/// Permiso, espacio aéreo adelante, sin GPS, aterrizaje y el link.
struct AvisosDeVuelo: View {
    let volando: Bool
    @EnvironmentObject var grabador: Grabador
    @State private var avisoCerrado = false

    private func aterrizo(_ ahora: Date) -> Bool {
        let m = grabador.movimientos
        guard let desde = m.enTierraDesde, m.quieto else { return false }
        return ahora.timeIntervalSince1970 * 1000 - desde > 60_000
    }

    var body: some View {
        if volando {
            VStack(spacing: 0) {
                if grabador.estado == .sinPermiso {
                    BandaDeVuelo(icono: "location.slash.fill", texto: "Vector no tiene permiso de ubicación. Activalo en Ajustes → Vector → Ubicación.", color: Tema.mal)
                }
                if let a = grabador.aviso?.aviso {
                    BandaDeVuelo(icono: "exclamationmark.triangle.fill", texto: Aviso.texto(a), color: Tema.aviso)
                }
                TimelineView(.periodic(from: .now, by: 5)) { ctx in
                    if aterrizo(ctx.date) && !avisoCerrado {
                        HStack(spacing: 16) {
                            Text("¿Terminaste el vuelo?").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                            Button("Sigo volando") { avisoCerrado = true }.foregroundStyle(.secondary)
                            Button("Terminar") { grabador.terminar() }.bold().foregroundStyle(Tema.ok)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 50)
                        .background(Tema.ok.opacity(0.14))
                    } else if let en = grabador.ultimaEn, ctx.date.timeIntervalSince(en) > 30 {
                        BandaDeVuelo(icono: "antenna.radiowaves.left.and.right.slash", texto: "Sin GPS hace \(Int(ctx.date.timeIntervalSince(en))) s: el avión no está donde se ve.", color: Tema.aviso)
                    }
                }
                if let aviso = grabador.avisoCompartir {
                    BandaDeVuelo(icono: "dot.radiowaves.left.and.right", texto: aviso, color: Tema.aviso)
                }
            }
            .background(Tema.noche)
            .onChange(of: grabador.movimientos.despegues.count) { avisoCerrado = false }
        }
    }
}

/// Abajo: en tierra, los totales de la ruta y Volar; en vuelo, los instrumentos, la frecuencia y los controles.
struct BandaDeAbajo: View {
    let volando: Bool
    let lectura: Lectura?
    let abrir: (MapaView.Hoja) -> Void
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        VStack(spacing: 0) {
            if volando {
                ConQuienHablas()
                Instrumentos(cuantos: 8, columnas: 4)
                ControlesDeVuelo(abrir: abrir)
            } else {
                ResumenDeRuta(abrir: abrir)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5) }
    }
}

/// La distancia, el tiempo y los litros, y Volar.
struct ResumenDeRuta: View {
    let abrir: (MapaView.Hoja) -> Void
    @ObservedObject private var activa = RutaActiva.shared
    @EnvironmentObject var grabador: Grabador
    @EnvironmentObject var sesion: Sesion
    @State private var aviones: [Avion] = []

    var body: some View {
        let t = Planilla.totales(Planilla.tramos(activa.puntos, avion: aviones.first { $0.id == activa.avionId }, vientos: activa.vientos, catalogo: DatosParaVolar.shared.catalogo))
        VStack(spacing: 0) {
            if grabador.track?.terminado != nil {
                Button { abrir(.grabado) } label: {
                    HStack {
                        Label("Vuelo grabado: \(grabador.track?.ruta.isEmpty == false ? grabador.track!.ruta : "sin ruta")", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath").lineLimit(1)
                        Spacer()
                        Text("Ver").foregroundStyle(Tema.cian)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
            }
            HStack(spacing: 16) {
                if activa.puntos.count > 1 {
                    Button { abrir(.ruta) } label: {
                        HStack(spacing: 18) {
                            dato(Aviso.nmCorto(t.nm), "NM")
                            if let m = t.minutos { dato(Self.reloj(m), "h") }
                            if let l = t.litros { dato("\(Int(l.rounded(.up)))", "L") }
                            Image(systemName: "chevron.up").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                        }
                        .frame(height: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre los tramos, el perfil y el combustible")
                } else {
                    Text("Tocá un aeródromo, o mantené apretado cualquier punto del mapa.")
                        .font(.footnote).foregroundStyle(.secondary).frame(height: 60)
                }
                Spacer(minLength: 0)
                Button { abrir(.volar) } label: {
                    Label("Volar", systemImage: "location.north.fill").font(.headline).foregroundStyle(Tema.noche)
                        .padding(.horizontal, 20).frame(height: 46).background(Tema.cian, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
        }
        .task { aviones = (try? await sesion.aviones()) ?? [] }
    }

    static func reloj(_ min: Double) -> String { let m = Int(min.rounded()); return String(format: "%d:%02d", m / 60, m % 60) }

    private func dato(_ v: String, _ u: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(v).font(Tema.numero(22))
            Text(u).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ControlesDeVuelo: View {
    let abrir: (MapaView.Hoja) -> Void
    @EnvironmentObject var grabador: Grabador
    @State private var confirmar = false

    var body: some View {
        HStack(spacing: 0) {
            boton("Ruta", "point.topleft.down.to.point.bottomright.curvepath") { abrir(.ruta) }
            boton("Buscar", "magnifyingglass") { abrir(.buscar) }
            if let c = grabador.compartido {
                ShareLink(item: c.url) { etiqueta(grabador.mirando > 0 ? "\(grabador.mirando) mirando" : "Link", "dot.radiowaves.left.and.right", Tema.cian) }.buttonStyle(.plain)
            }
            boton("Más", "ellipsis") { abrir(.enVuelo) }
            boton("Terminar", "stop.fill", Tema.mal) { confirmar = true }
        }
        .frame(height: 56)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
        .confirmationDialog("¿Terminar el vuelo?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Terminar", role: .destructive) { grabador.terminar() }
        } message: {
            Text(grabador.compartido != nil
                 ? "Deja de grabar y el link muestra que terminó. El recorrido queda guardado para bajarlo o registrarlo."
                 : "Deja de grabar. El recorrido queda guardado para bajarlo o registrarlo.")
        }
    }

    private func boton(_ t: String, _ i: String, _ color: Color = .white, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) { etiqueta(t, i, color) }.buttonStyle(.plain)
    }

    private func etiqueta(_ t: String, _ i: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: i).font(.system(size: 18, weight: .semibold)).frame(height: 20)
            Text(t).font(.caption2.weight(.semibold))
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

/// Con quién hablás donde estás: la torre, el control o, en clase G, quién da información.
struct ConQuienHablas: View {
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        if let d = grabador.dependencia {
            HStack(spacing: 12) {
                Image(systemName: d.tipo == .claseG ? "antenna.radiowaves.left.and.right" : "headphones")
                    .foregroundStyle(d.tipo == .claseG ? Color.secondary : Tema.cian)
                if d.mhz.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.donde).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let n = d.nota { Text(n).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.distintivo).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(d.donde).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(d.mhz.prefix(2).joined(separator: "  ")).font(Tema.numero(20)).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
        }
    }
}

enum Hora {
    private static func formato(_ f: String, _ z: TimeZone) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        d.timeZone = z
        return d
    }
    private static let local = formato("HH:mm", TimeZone(identifier: "America/Argentina/Buenos_Aires")!)
    private static let zulu = formato("HH:mm", TimeZone(identifier: "UTC")!)
    /// La hora en Argentina, "15:42", pase lo que pase con el huso del teléfono.
    static func argentina(_ d: Date) -> String { local.string(from: d) }
    static func utc(_ d: Date) -> String { zulu.string(from: d) }
}

enum Reloj {
    /// "4:05" hasta una hora, "1:04:05" desde ahí (`reloj` de `lib/cronometros.ts`).
    static func texto(_ segundos: TimeInterval) -> String {
        let s = max(0, Int(segundos))
        let h = s / 3600, m = s % 3600 / 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s % 60) : String(format: "%d:%02d", m, s % 60)
    }
}
