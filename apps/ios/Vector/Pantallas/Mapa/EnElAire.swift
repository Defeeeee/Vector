import SwiftUI

// Lo que se ve volando (0.13): la banda fina que se agranda, el panel del costado cuando la pantalla es baja y
// el modo cabina, con letra grande y tres cosas: a dónde vas, con quién hablás y el mapa.

/// Cómo se acomoda la pantalla en vuelo.
enum Cabina {
    static let clave = "vector.cabina"
    static let anchoPanel: CGFloat = 320
}

// MARK: - La banda fina

/// Una sola fila con lo que se mira seguido. Tocar la flecha (o deslizarla) la abre con los ocho datos, a quién
/// llamás después y los controles.
struct BandaFina: View {
    let abrir: (MapaView.Hoja) -> Void
    @EnvironmentObject var grabador: Grabador
    @AppStorage("vector.banda.abierta") private var abierta = false

    var body: some View {
        VStack(spacing: 0) {
            if abierta {
                ConQuienHablas()
                ProximaFrecuencia()
                Instrumentos(cuantos: 8, columnas: 4)
                ControlesDeVuelo(abrir: abrir)
            }
            HStack(spacing: 0) {
                if abierta {
                    Text("Tocá un dato para cambiarlo").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 18)
                } else {
                    Instrumentos(cuantos: 3, columnas: 3).frame(maxWidth: .infinity)
                    FrecuenciaCorta().frame(width: 118)
                        .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.5) }
                }
                Button { cambiar(!abierta) } label: {
                    Image(systemName: "chevron.up").font(.system(size: 17, weight: .bold)).foregroundStyle(Tema.cian)
                        .rotationEffect(.degrees(abierta ? 180 : 0)).frame(width: 48, height: abierta ? 38 : 54).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(abierta ? "Achicar los datos" : "Ver todos los datos y Terminar")
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 18).onEnded { g in
            if g.translation.height < -20 { cambiar(true) } else if g.translation.height > 20 { cambiar(false) }
        })
    }

    private func cambiar(_ a: Bool) { withAnimation(.snappy(duration: 0.24)) { abierta = a } }
}

/// La frecuencia de ahora en dos renglones: el número y de quién es.
struct FrecuenciaCorta: View {
    @EnvironmentObject var grabador: Grabador
    var tamano: CGFloat = 21
    var body: some View {
        let d = grabador.dependencia
        VStack(spacing: 1) {
            Text(d == nil ? "RADIO" : d!.mhz.isEmpty ? "SIN CONTROL" : d!.distintivo.uppercased()).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary).lineLimit(1)
            Text(d?.mhz.first ?? (d == nil ? "—" : "Clase G")).font(Tema.numero(tamano)).foregroundStyle(d?.mhz.isEmpty == false ? Tema.cian : .white)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}

/// A quién llamás después y cuánto falta.
struct ProximaFrecuencia: View {
    var grande = false
    @EnvironmentObject var grabador: Grabador
    var body: some View {
        if let s = grabador.siguienteDependencia {
            let d = s.dependencia, min = grabador.ultima?.gsKt.flatMap { $0 > 20 ? s.desdeNm / $0 * 60 : nil }
            HStack(spacing: 12) {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Después, \(d.mhz.isEmpty ? "sin control" : d.distintivo)").font(grande ? .headline : .subheadline).lineLimit(1)
                    Text("en \(Aviso.nmCorto(s.desdeNm)) NM" + (min.map { " · \(Ruta.duracionCorta($0))" } ?? "")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let m = d.mhz.first { Text(m).font(Tema.numero(grande ? 24 : 18)).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - El panel del costado

/// Con el teléfono acostado no hay alto para bandas: todo va a la izquierda y el mapa queda entero al lado.
struct PanelDeVuelo: View {
    let abrir: (MapaView.Hoja) -> Void
    let verRuta: () -> Void
    /// En el iPad sobra alto: van también los ocho datos.
    let alto: CGFloat
    @AppStorage(Cabina.clave) private var cabina = false

    var body: some View {
        VStack(spacing: 0) {
            if cabina {
                ProximoGrande(abrir: verRuta)
                ScrollView { VStack(spacing: 0) { DatosGrandes(); FrecuenciaGrande(); ProximaFrecuencia(grande: true); if alto > 700 { Instrumentos(cuantos: 8, columnas: 2) } } }.scrollBounceBehavior(.basedOnSize)
                BotonesDeCabina(abrir: abrir)
            } else {
                ProximoPunto(abrir: verRuta, angosto: true)
                ScrollView {
                    VStack(spacing: 0) {
                        ConQuienHablas()
                        ProximaFrecuencia()
                        Instrumentos(cuantos: 8, columnas: 2)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                ControlesDeVuelo(abrir: abrir)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Modo cabina

/// A dónde vas, para leerlo de reojo y con sol: blanco sobre negro.
struct ProximoGrande: View {
    let abrir: () -> Void
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var datos = DatosParaVolar.shared

    var body: some View {
        let l = grabador.ultima
        Button(action: abrir) {
            if let p = grabador.puntoProximo, let l {
                let h = Ruta.hacia(Punto(lat: l.lat, lon: l.lon), p.punto, l.gsKt)
                let v = datos.catalogo.variacionW(cerca: Punto(lat: l.lat, lon: l.lon))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.up").font(.system(size: 34, weight: .heavy)).foregroundStyle(Tema.magenta)
                            .rotationEffect(.degrees(h.rumboT - (l.rumbo ?? h.rumboT))).frame(width: 42)
                        Text(Planilla.nombreCorto(p)).font(Tema.display(34)).lineLimit(1).minimumScaleFactor(0.5)
                        Spacer(minLength: 0)
                        if let e = h.eteMin { Text(Ruta.duracionCorta(e)).font(Tema.numero(24)).lineLimit(1).minimumScaleFactor(0.7) }
                    }
                    HStack(alignment: .firstTextBaseline) {
                        cifra(Aviso.nmCorto(h.distanciaNm), "NM")
                        Spacer(minLength: 8)
                        cifra(Planilla.rumbo(v.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT), v == nil ? "verd." : "mag.")
                    }
                }
            } else {
                Text(l == nil ? "Esperando el GPS" : "Sin ruta: tocá Más cercano").font(Tema.display(24)).frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func cifra(_ v: String, _ u: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(v).font(Tema.numero(46)).lineLimit(1).minimumScaleFactor(0.6)
            Text(u).font(.headline).foregroundStyle(Color.white.opacity(0.75))
        }
    }
}

/// Velocidad y altura, enormes.
struct DatosGrandes: View {
    @EnvironmentObject var grabador: Grabador
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 0) {
                ForEach([Instrumento.gs, .alt]) { q in
                    let v = q.valor(grabador, ctx.date)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(q.rotulo).font(Tema.mono(13, .semibold)).foregroundStyle(Color.white.opacity(0.75))
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(v.0).font(Tema.numero(42)).lineLimit(1).minimumScaleFactor(0.5)
                            if let u = v.1 { Text(u).font(.headline).foregroundStyle(Color.white.opacity(0.75)) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1) }
    }
}

struct FrecuenciaGrande: View {
    @EnvironmentObject var grabador: Grabador
    var body: some View {
        if let d = grabador.dependencia {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(d.distintivo).font(.title3.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if let m = d.mhz.first { Text(m).font(Tema.numero(42)).foregroundStyle(Tema.cian).lineLimit(1).fixedSize() }
            }
            .padding(.horizontal, 18).padding(.vertical, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1) }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Botones para el dedo con turbulencia: 72 puntos de alto y a los bordes.
struct BotonesDeCabina: View {
    let abrir: (MapaView.Hoja) -> Void
    @AppStorage(Cabina.clave) private var cabina = false
    var body: some View {
        HStack(spacing: 0) {
            boton("Más cercano", "scope", Tema.aviso) { abrir(.cercanos) }
            Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1)
            boton("Buscar", "magnifyingglass", .white) { abrir(.buscar) }
            Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1)
            boton("Salir", "rectangle.compress.vertical", .white) { withAnimation(.snappy) { cabina = false } }
                .accessibilityLabel("Salir del modo cabina")
        }
        .frame(height: 72)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1) }
    }

    private func boton(_ t: String, _ i: String, _ c: Color, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            VStack(spacing: 5) { Image(systemName: i).font(.system(size: 24, weight: .bold)); Text(t).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8) }
                .foregroundStyle(c).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Más cercano

/// A dónde ir si algo anda mal: los aeródromos por distancia, con la pista más larga, el viento, la frecuencia y
/// el directo de un toque. Todo del teléfono: anda sin señal (el viento, con el último METAR que bajó).
struct MasCercano: View {
    let lectura: Lectura?
    let volando: Bool
    let ver: (Lugar) -> Void
    @ObservedObject private var datos = DatosParaVolar.shared
    @ObservedObject private var tiempo = TiempoEnElMapa.shared
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var ayudas = AyudasDeVuelo.shared
    @EnvironmentObject var grabador: Grabador
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            Group {
                if let l = grabador.ultima ?? lectura { lista(l) } else {
                    Text("Sin posición del GPS no se sabe qué tenés cerca.").foregroundStyle(.secondary).padding(20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .background(Tema.noche)
            .navigationTitle("Más cercano")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { cerrar() } } }
        }
        .task {
            while volando, !Task.isCancelled {
                await ayudas.calcularPlaneo(grabador.ultima, avionId: activa.avionId, viento: grabador.vientoDelPlan)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func lista(_ l: Lectura) -> some View {
        let p = Punto(lat: l.lat, lon: l.lon), v = datos.catalogo.variacionW(cerca: p)
        let cerca = Ruta.cercanos(p, datos.datos?.aerodromos ?? [], 12)
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(cerca.enumerated()), id: \.element.id) { i, c in
                    fila(c, l, v, primero: i == 0)
                }
                if volando, ayudas.planeo(activa.avionId) != nil {
                    Text("El planeo es hasta la elevación del aeródromo, con la altura del GPS y \(ayudas.conViento == nil ? "sin viento" : "el viento del plan"). No cuenta el viraje ni el circuito.").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.top, 18)
                }
                Text("Por distancia, sin mirar si la pista alcanza ni si está abierta: elegís vos. Las pistas salen del AIP y de MADHEL; el viento, del METAR más cercano.")
                    .font(.caption).foregroundStyle(.secondary).padding(18)
            }
        }
    }

    private func fila(_ c: Ruta.Cercano, _ l: Lectura, _ v: Double?, primero: Bool) -> some View {
        let a = c.aerodromo, lugar = Punto(lat: a.lat, lon: a.lon)
        let gs = l.gsKt ?? 0
        return HStack(spacing: 14) {
            Button {
                if let x = datos.catalogo.lugares.first(where: { $0.clase == .aerodromo && $0.codigo == a.codigo }) { cerrar(); ver(x) }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(a.codigo).font(Tema.mono(primero ? 22 : 18, .semibold))
                        Text(a.nombre).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text("\(Aviso.nmCorto(c.distanciaNm)) NM  \(Planilla.rumbo(v.map { Nav.aMagnetico(c.rumboT, $0) } ?? c.rumboT))" + (gs > 20 ? "  \(Ruta.duracionCorta(c.distanciaNm / gs * 60))" : ""))
                        .font(Tema.mono(15, .semibold)).foregroundStyle(.white)
                    if volando { planeo(a.codigo) }
                    Text(pista(a, lugar)).font(.footnote).foregroundStyle(.secondary)
                    if let r = a.torre.map({ "\($0.distintivo) \($0.mhz.first ?? "")" }) ?? a.canal.first.map({ "Canal \($0)" }) {
                        Label(r, systemImage: "headphones").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Muestra el aeródromo")
            if volando {
                Button {
                    activa.directoA(PuntoRuta(codigo: a.codigo, nombre: a.nombre, lat: a.lat, lon: a.lon))
                    cerrar()
                } label: {
                    VStack(spacing: 4) { Image(systemName: "arrow.right").font(.system(size: 20, weight: .bold)); Text("Directo").font(.footnote.weight(.bold)) }
                        .foregroundStyle(Tema.noche).frame(width: 78, height: 64).background(primero ? Tema.aviso : Tema.cian, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Directo a \(a.nombre)")
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
    }

    @ViewBuilder
    private func planeo(_ codigo: String) -> some View {
        switch ayudas.llegadas[codigo] {
        case .con(let ft):
            Text("Planeando llegás con \(Formato.entero(Int((ft / 50).rounded(.down)) * 50)) ft").font(.footnote.weight(.semibold)).foregroundStyle(ft >= 500 ? Tema.ok : Tema.aviso)
        case .no: Text("Planeando no llegás").font(.footnote.weight(.semibold)).foregroundStyle(Tema.mal)
        case .nose: Text("Planeando: falta el terreno del camino").font(.footnote).foregroundStyle(.secondary)
        case nil: EmptyView()
        }
    }

    /// "05/23 · 1.700 m · viento 12 kt de frente, 4 cruzado (23)".
    private func pista(_ a: DatosVuelo.Aerodromo, _ p: Punto) -> String {
        guard let larga = a.pistas.max(by: { ($0.largoFt ?? 0) < ($1.largoFt ?? 0) }) else { return "Pista sin dato" }
        var t = "\(larga.nombre)" + (larga.largoFt.map { " · \(Formato.entero(Int(($0 * 0.3048 / 10).rounded()) * 10)) m" } ?? " · largo sin dato")
        if let (e, _) = tiempo.cerca(p, nm: 30), e.vigente, let w = e.viento {
            if w.kt < 1 { t += " · viento calmo" } else if let de = w.de {
                let x = larga.conViento(de: de, kt: w.kt)
                t += " · por la \(x.cabecera): \(Int(x.frente.rounded())) kt de frente, \(Int(x.cruzado.rounded())) cruzado"
            } else { t += " · viento variable \(Int(w.kt)) kt" }
        }
        return t
    }
}
