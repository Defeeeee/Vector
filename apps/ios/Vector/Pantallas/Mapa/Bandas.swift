import SwiftUI

// Las bandas de borde a borde del Mapa: la ruta arriba y lo de ahora abajo.

/// La barra del Mapa: siempre la misma, en tierra y en vuelo, en el teléfono y en el iPad. Cada botón con su
/// nombre; el que está prendido, en cian.
struct BarraDelMapa: View {
    @Binding var ventana: MapaView.Ventana?
    @Binding var seguir: Bool
    @Binding var derrotaArriba: Bool
    let hayPosicion: Bool
    let ancha: Bool
    var volando = false
    let buscar: () -> Void
    let cercanos: () -> Void
    var vuelos: () -> Void = {}
    var ajustes: () -> Void = {}
    var revisiones: () -> Void = {}
    var examen: () -> Void = {}
    @EnvironmentObject var navegacion: Navegacion

    var body: some View {
        HStack(spacing: 0) {
            // El Mapa no lleva las pestañas de abajo: por acá se sale a las otras secciones.
            Menu {
                Button("Inicio", systemImage: "house") { navegacion.pestana = 0 }
                Button("Bitácora", systemImage: "book.closed") { navegacion.pestana = 1 }
                Button("Planes", systemImage: "doc.text") { navegacion.pestana = 2 }
                Button("Aeródromos", systemImage: "airplane.departure") { navegacion.pestana = 5 }
                Divider()
                Button("Vuelos grabados", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath", action: vuelos)
                Button("Planeo, bajada y circuito", systemImage: "slider.horizontal.3", action: ajustes)
                if !volando {
                    Divider()
                    Button("Revisiones del instructor", systemImage: "text.bubble", action: revisiones)
                    Button("Navegación de examen", systemImage: "pencil.and.ruler", action: examen)
                }
            } label: { cara("Menú", "line.3.horizontal", activo: false) }
            .accessibilityHint("Las otras secciones, los vuelos grabados y los ajustes")
            boton("Capas", "square.3.layers.3d", activo: ventana == .capas) { abrir(.capas) }
            boton("Ruta", "point.topleft.down.to.point.bottomright.curvepath", activo: ventana == .ruta) { abrir(.ruta) }
            if volando {
                // En el aire lo primero es a dónde ir; buscar queda al lado.
                boton("Buscar", "magnifyingglass", activo: false, buscar)
                Button(action: cercanos) {
                    HStack(spacing: 7) {
                        Image(systemName: "scope").font(.system(size: 17, weight: .bold))
                        Text("Cercano").font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(Tema.noche)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: ancha ? 190 : .infinity, minHeight: 40)
                    .background(Tema.aviso, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 4)
                .accessibilityLabel("Aeródromo más cercano")
            } else {
            Button(action: buscar) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold))
                    Text(ancha ? "Buscar un aeródromo, un punto o una ruta" : "Buscar").font(.subheadline).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .frame(maxWidth: ancha ? 380 : .infinity, minHeight: 38)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            }
            if ancha { Spacer(minLength: 0) }
            boton(derrotaArriba ? "Derrota" : "Norte", derrotaArriba ? "location.north.line.fill" : "arrow.up.circle", activo: derrotaArriba) {
                derrotaArriba.toggle()
                if hayPosicion { seguir = true }
            }
            .accessibilityHint("Cambia qué va arriba en el mapa")
            boton("Seguir", seguir ? "location.fill" : "location", activo: seguir) { seguir.toggle() }
                .disabled(!hayPosicion)
                .opacity(hayPosicion ? 1 : 0.35)
        }
        .padding(.horizontal, 6)
        .frame(height: 54)
    }

    private func abrir(_ v: MapaView.Ventana) { withAnimation(.snappy(duration: 0.22)) { ventana = ventana == v ? nil : v } }

    private func boton(_ t: String, _ i: String, activo: Bool, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) { cara(t, i, activo: activo) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(activo ? .isSelected : [])
    }

    private func cara(_ t: String, _ i: String, activo: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: i).font(.system(size: 18, weight: .semibold)).frame(height: 21)
            Text(t).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(activo ? Tema.cian : .white)
        .frame(width: ancha ? 60 : volando ? 48 : 52, height: 54)
        .contentShape(Rectangle())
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
    /// En el panel del costado: sin el nombre largo, los datos no entraban.
    var angosto = false

    var body: some View {
        if let p = grabador.puntoProximo, let l = grabador.ultima {
            let h = Ruta.hacia(Punto(lat: l.lat, lon: l.lon), p.punto, l.gsKt)
            let v = datos.catalogo.variacionW(cerca: Punto(lat: l.lat, lon: l.lon))
            Button(action: abrir) {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 22, weight: .bold))
                        .rotationEffect(.degrees(h.rumboT - (l.rumbo ?? h.rumboT)))
                        .foregroundStyle(Tema.magenta)
                        .frame(width: angosto ? 22 : 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Planilla.nombreCorto(p)).font(Tema.display(22)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(angosto ? h.eteMin.map(Ruta.duracionCorta) ?? "" : p.nombre).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    dato(Aviso.nmCorto(h.distanciaNm), "NM")
                    dato(Planilla.rumbo(v.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT), v == nil ? "verd." : "mag.")
                    if !angosto, let ete = h.eteMin { dato(Hora.argentina(Date.now.addingTimeInterval(ete * 60)), Ruta.duracionCorta(ete)) }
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
                if let g = grabador.descenso, let d = grabador.ruta.last, (grabador.ultima?.gsKt ?? 0) > 40,
                   let t = Descenso.texto(g, en: Planilla.nombreCorto(d), vario: Navegar.vario(grabador.track?.puntos ?? [], .now)) {
                    BandaDeVuelo(icono: "arrow.down.right", texto: t, color: g.fpmNecesario > 1000 ? Tema.aviso : Tema.cian)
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
    let ancha: Bool
    let avion: Avion?
    let abrir: (MapaView.Hoja) -> Void
    let verRuta: () -> Void
    @AppStorage(Cabina.clave) private var cabina = false

    var body: some View {
        VStack(spacing: 0) {
            if volando, cabina {
                DatosGrandes()
                FrecuenciaGrande()
                BotonesDeCabina(abrir: abrir)
            } else if volando, ancha {
                Instrumentos(cuantos: 8, columnas: 8)
                HStack(spacing: 0) { ConQuienHablas().frame(maxWidth: 380); ProximaFrecuencia(); ControlesDeVuelo(abrir: abrir).frame(minWidth: 380) }
                    .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
            } else if volando {
                BandaFina(abrir: abrir)
            } else {
                ResumenDeRuta(avion: avion, abrir: abrir, verRuta: verRuta)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5) }
    }
}

/// Los totales de la ruta, siempre en el mismo lugar, y Volar.
struct ResumenDeRuta: View {
    let avion: Avion?
    let abrir: (MapaView.Hoja) -> Void
    let verRuta: () -> Void
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var prep = Preparacion.shared
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        let t = Planilla.totales(Planilla.tramos(activa.puntos, avion: avion, vientos: activa.vientos, catalogo: DatosParaVolar.shared.catalogo))
        // Con el plan hecho, los mismos números que muestra él (incluyen el ascenso).
        let plan = prep.vigente(prep.entrada(activa))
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
            HStack(spacing: 12) {
                if activa.puntos.count > 1 {
                    Button(action: verRuta) {
                        HStack(spacing: 0) {
                            dato("DIST", t.nm < 100 ? Aviso.nmCorto(t.nm) : "\(Int(t.nm.rounded()))", "NM")
                            dato("ETE", (plan?.minutos ?? t.minutos).map(Self.reloj) ?? "—", nil)
                            dato("COMB", (plan?.combustible?.vueloL ?? t.litros).map { "\(Int($0.rounded(.up)))" } ?? "—", t.litros == nil ? nil : "L")
                            dato("VIENTO", viento(t), activa.vientos == nil ? nil : "kt")
                        }
                        .frame(maxWidth: 460)
                        .frame(height: 58)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre la ruta")
                } else {
                    Text(activa.puntos.isEmpty ? "Tocá un aeródromo para empezar la ruta, o mantené apretado cualquier punto del mapa." : "Sumá otro punto para ver la distancia y el tiempo.")
                        .font(.footnote).foregroundStyle(.secondary).frame(minHeight: 58)
                }
                Spacer(minLength: 0)
                Button { abrir(.volar) } label: {
                    Label("Volar", systemImage: "location.north.fill").font(.headline).foregroundStyle(Tema.noche)
                        .padding(.horizontal, 16).frame(height: 44).background(Tema.cian, in: Capsule())
                        .fixedSize()
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    /// Lo que empuja o frena en promedio: "+8", "−12".
    private func viento(_ t: Planilla.Totales) -> String {
        guard activa.vientos != nil, let m = t.minutos, let tas = avion?.cruise_tas_kt, let c = NavLog.componente(nm: t.nm, minutos: m, tasKt: tas) else { return "—" }
        let k = Int(c.rounded())
        return k == 0 ? "0" : "\(k > 0 ? "+" : "−")\(abs(k))"
    }

    static func reloj(_ min: Double) -> String { let m = Int(min.rounded()); return String(format: "%d:%02d", m / 60, m % 60) }

    private func dato(_ r: String, _ v: String, _ u: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(r).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(v).font(Tema.numero(19))
                if let u { Text(u).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Grabando desde cuándo, el link, más y terminar.
struct ControlesDeVuelo: View {
    let abrir: (MapaView.Hoja) -> Void
    @EnvironmentObject var grabador: Grabador
    @State private var confirmar = false

    var body: some View {
        HStack(spacing: 0) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(spacing: 8) {
                    Circle().fill(Tema.mal).frame(width: 9, height: 9)
                    Text(Reloj.texto(ctx.date.timeIntervalSince1970 - (grabador.track?.inicio ?? ctx.date.timeIntervalSince1970 * 1000) / 1000)).font(Tema.numero(17))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 18)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Grabando el vuelo")
            }
            if let c = grabador.compartido {
                ShareLink(item: c.url) { etiqueta(grabador.mirando > 0 ? "\(grabador.mirando) mirando" : "Link", "dot.radiowaves.left.and.right", Tema.cian) }.buttonStyle(.plain)
            }
            Button { abrir(.enVuelo) } label: { etiqueta("Más", "ellipsis", .white) }.buttonStyle(.plain)
            Button { confirmar = true } label: { etiqueta("Terminar", "stop.fill", Tema.mal) }.buttonStyle(.plain)
        }
        .frame(height: 50)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
        .confirmationDialog("¿Terminar el vuelo?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Terminar", role: .destructive) { grabador.terminar() }
        } message: {
            Text(grabador.compartido != nil
                 ? "Deja de grabar y el link muestra que terminó. El recorrido queda guardado para bajarlo o registrarlo."
                 : "Deja de grabar. El recorrido queda guardado para bajarlo o registrarlo.")
        }
    }

    private func etiqueta(_ t: String, _ i: String, _ color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: i).font(.system(size: 16, weight: .semibold))
            Text(t).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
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
