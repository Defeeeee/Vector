import SwiftUI

/// Lo que se tocó en el mapa.
struct QueHay: Equatable {
    var lugares: [Lugar]
    var punto: Punto
}

/// Qué hay acá: el aeródromo o el punto, a qué distancia y rumbo te queda, el METAR, los espacios aéreos
/// de ese lugar con quién se habla, y qué hacer con él: directo, sumarlo a la ruta o abrir la ficha.
struct VistaQueHay: View {
    let que: QueHay
    let volando: Bool
    let lectura: Lectura?
    let abrirFicha: (String) -> Void
    var verCircuito: (Punto) -> Void = { _ in }
    let cerrar: () -> Void
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @ObservedObject private var tiempo = TiempoEnElMapa.shared
    @EnvironmentObject var grabador: Grabador
    @State private var cual = 0

    private var lugar: Lugar {
        que.lugares.indices.contains(cual) ? que.lugares[cual] : Lugar(clase: .coordenada, codigo: "", nombre: "Posición", lat: que.punto.lat, lon: que.punto.lon)
    }

    var body: some View {
        let l = lugar
        let p = datos.catalogo.puntoDeRuta(l)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if que.lugares.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(Array(que.lugares.prefix(6).enumerated()), id: \.offset) { i, x in
                                Button { cual = i } label: {
                                    Text(x.codigo.isEmpty || x.codigo.contains("/") ? "Punto" : x.codigo).font(Tema.mono(14, .semibold))
                                        .foregroundStyle(i == cual ? Tema.cian : .secondary)
                                        .padding(.vertical, 8)
                                        .overlay(alignment: .bottom) { Rectangle().fill(i == cual ? Tema.cian : .clear).frame(height: 2) }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(titulo(l)).font(Tema.display(26)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(subtitulo(l)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: cerrar) { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Cerrar")
                }
                acciones(l, p)
                if let a = lectura {
                    let h = Ruta.hacia(Punto(lat: a.lat, lon: a.lon), l.punto, a.gsKt)
                    let v = datos.catalogo.variacionW(cerca: Punto(lat: a.lat, lon: a.lon))
                    Text("A \(Aviso.nmCorto(h.distanciaNm)) NM, \(Planilla.rumbo(v.map { Nav.aMagnetico(h.rumboT, $0) } ?? h.rumboT))\(v == nil ? " verdadero" : " magnético")" + (h.eteMin.map { " · \(Ruta.duracionCorta($0))" } ?? ""))
                        .font(Tema.mono(14))
                }
                if let f = l.frecuencia { Label(f, systemImage: "headphones").font(.subheadline.weight(.semibold)) }
                if l.clase == .aerodromo {
                    metar(l)
                    pistas(l)
                    if let a = datos.aerodromo(l.codigo) { CircuitoDelAerodromo(aerodromo: a) { verCircuito(l.punto) } }
                }
                espacios
            }
            .padding(20)
            .padding(.top, 6)
        }
        .onChange(of: que) { cual = 0 }
    }

    private func titulo(_ l: Lugar) -> String {
        l.clase == .coordenada ? (l.nombre.isEmpty || l.nombre == "Posición" ? "Este punto" : l.nombre) : l.codigo
    }

    private func subtitulo(_ l: Lugar) -> String {
        switch l.clase {
        case .aerodromo: l.nombre + (l.controlado == true ? " · Controlado" : l.controlado == false ? " · No controlado" : "")
        case .coordenada: Catalogo.token(l.lat, l.lon).replacingOccurrences(of: "/", with: " ")
        case .vfr: "Punto VFR · \(l.nombre)"
        default: l.nombre
        }
    }

    @ViewBuilder
    private func acciones(_ l: Lugar, _ p: PuntoRuta) -> some View {
        let enRuta = activa.puntos.indices.first { Nav.distanciaNm(activa.puntos[$0].punto, l.punto) < 0.05 }
        HStack(spacing: 10) {
            if volando, lectura != nil {
                accion("Directo", "arrow.right", principal: true) { activa.directoA(p); cerrar() }
            }
            if let i = enRuta {
                accion("Quitar", "minus") { activa.editar { $0.quitar(i) }; cerrar() }
            } else {
                accion(activa.ruta.vacia ? "Empezar acá" : "A la ruta", "plus", principal: !volando) {
                    let desde = volando ? max(0, grabador.proximo - 1) : 0
                    activa.editar { $0.agregarDondeConviene(p, desde: desde) }
                    cerrar()
                }
                if activa.puntos.count > 1 { accion("Al final", "arrow.right.to.line") { activa.editar { $0.agregarAlFinal(p) }; cerrar() } }
            }
            if l.clase == .aerodromo { accion("Ficha", "info.circle") { abrirFicha(l.codigo) } }
        }
    }

    private func accion(_ t: String, _ icono: String, principal: Bool = false, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            VStack(spacing: 5) {
                Image(systemName: icono).font(.system(size: 18, weight: .semibold))
                Text(t).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(principal ? Tema.noche : .white)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(principal ? Tema.cian : Tema.tarjetaAlta, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func metar(_ l: Lugar) -> some View {
        if let (e, nm) = tiempo.cerca(l.punto, nm: 30) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Rotulo(nm < 3 ? "METAR" : "METAR de \(e.icaoId), a \(Int(nm.rounded())) NM")
                    Spacer()
                    if e.vigente, let c = e.fltCat { CategoriaPildora(categoria: c) }
                }
                let datos = [("VIENTO", e.vientoTexto), ("VISIB.", e.visibilidadTexto), ("TECHO", e.techoTexto),
                             ("TEMP. / ROCÍO", e.temp.map { t in "\(Int(t.rounded()))°" + (e.dewp.map { " / \(Int($0.rounded()))°" } ?? "") }), ("QNH", e.altim.map { "\(Int($0.rounded())) hPa" })]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: 3), alignment: .leading, spacing: 12) {
                    ForEach(datos, id: \.0) { r, v in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
                            Text(v ?? "—").font(Tema.numero(17, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                }
                .padding(.vertical, 6)
                Text(e.rawOb).font(Tema.mono(12)).foregroundStyle(.secondary).textSelection(.enabled)
                Text(e.vigente ? "De \(Formato.hace(e.hora))." : "Es de \(Formato.hace(e.hora)): puede haber cambiado.")
                    .font(.caption).foregroundStyle(e.vigente ? Color.secondary : Tema.aviso)
            }
        }
    }

    /// Cada pista con la cabecera que queda de frente al viento del METAR (los dos, verdaderos).
    @ViewBuilder
    private func pistas(_ l: Lugar) -> some View {
        if !l.pistas.isEmpty {
            let viento = tiempo.cerca(l.punto, nm: 10).flatMap { $0.0.vigente ? $0.0.viento : nil }
            VStack(alignment: .leading, spacing: 10) {
                Rotulo("Pistas")
                ForEach(l.pistas, id: \.nombre) { p in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(p.nombre.split(separator: "/").map { $0.first!.isNumber && $0.prefix(2).allSatisfy(\.isNumber) && $0.count > 1 ? String($0) : "0\($0)" }.joined(separator: "/")).font(Tema.mono(16, .semibold))
                        if let m = p.largoFt { Text("\(Formato.entero(Int((m / 3.28084 / 10).rounded()) * 10)) m").font(Tema.mono(13)).foregroundStyle(.secondary) }
                        Spacer(minLength: 4)
                        if let v = viento, let de = v.de, v.kt >= 1 {
                            let c = p.conViento(de: de, kt: v.kt)
                            Text("Por la \(c.cabecera): \(Int(c.frente.rounded())) kt de frente, \(Int(c.cruzado.rounded())) cruzado").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var espacios: some View {
        let p = lugar.punto
        let adentro = (datos.datos?.espacios ?? []).filter { EnVuelo.dentro($0, p) }
        if !adentro.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Rotulo("Espacios aéreos acá")
                ForEach(adentro) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.nombre).font(.subheadline.weight(.semibold))
                            Text(e.limites).font(Tema.mono(12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let d = e.dependencia {
                            Text(([d.distintivo] + d.mhz).joined(separator: "\n")).font(Tema.mono(12)).multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
        }
    }
}

/// Buscar un punto para sumarlo a la ruta, o escribir la ruta entera.
struct BuscarEnElMapa: View {
    let volando: Bool
    let lectura: Lectura?
    let elegir: (Lugar) -> Void
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var grabador: Grabador
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @Environment(\.dismiss) private var cerrar
    @State private var texto = ""
    @State private var guardadas: [RutaGuardada] = []
    @FocusState private var escribiendo: Bool

    private var esRuta: Bool { RutaEscrita.tokens(texto).count > 1 }

    var body: some View {
        NavigationStack {
            List {
                if esRuta {
                    Section {
                        Button { Task { await activa.escribir(texto); cerrar() } } label: {
                            Label("Usar \(RutaEscrita.tokens(texto).joined(separator: " "))", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                .foregroundStyle(Tema.cian)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                let encontrados = esRuta ? [] : datos.catalogo.buscar(texto)
                ForEach(encontrados) { l in fila(l) }
                if texto.isEmpty {
                    if let l = lectura {
                        Section { ForEach(Ruta.cercanos(Punto(lat: l.lat, lon: l.lon), datos.datos?.aerodromos ?? [], 8)) { c in
                            if let x = datos.catalogo.lugares.first(where: { $0.clase == .aerodromo && $0.codigo == c.aerodromo.codigo }) { fila(x) }
                        } } header: { Rotulo("Los más cercanos") }
                    }
                    if !guardadas.isEmpty {
                        Section { ForEach(guardadas) { g in
                            Button {
                                if let a = g.aircraft_id { activa.avionId = a }
                                Task { await activa.escribir(g.ruta); cerrar() }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.nombre).foregroundStyle(.primary)
                                    Text(g.ruta).font(Tema.mono(12)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { i in
                            let ids = i.map { guardadas[$0].id }
                            guardadas.remove(atOffsets: i)
                            Task { for id in ids { await sesion.borrarRuta(id) } }
                        }
                        } header: { Rotulo("Tus rutas") }
                    }
                } else if encontrados.isEmpty && !esRuta && texto.count >= 2 {
                    Text("Nada con «\(texto)». Una ruta va con espacios: SADF UGIMI SAAK.").foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Tema.noche)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Punto o ruta entera", text: $texto)
                        .font(Tema.mono(18, .semibold))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($escribiendo)
                        .submitLabel(.go)
                        .onSubmit { if esRuta { Task { await activa.escribir(texto); cerrar() } } else if let l = datos.catalogo.buscar(texto).first { sumar(l) } }
                    if activa.ubicando { ProgressView() }
                    else if !texto.isEmpty { Button { texto = "" } label: { Image(systemName: "xmark.circle.fill") }.foregroundStyle(.secondary).accessibilityLabel("Borrar") }
                }
                .padding(.horizontal, 20)
                .frame(height: 56)
                .background(Tema.tarjeta)
            }
            .navigationTitle("Buscar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { cerrar() } }
                if !activa.ruta.vacia {
                    ToolbarItem(placement: .primaryAction) { Button("Editar la ruta") { texto = activa.ruta.texto } }
                }
            }
        }
        .onAppear { escribiendo = true }
        .task { guardadas = (try? await sesion.rutasGuardadas()) ?? [] }
    }

    private func sumar(_ l: Lugar) {
        let p = datos.catalogo.puntoDeRuta(l)
        if volando {
            // En vuelo, sumar sin mirar es cambiar la ruta sin querer: se muestra qué hay y se elige.
            elegir(l)
        } else {
            activa.editar { $0.agregarAlFinal(p) }
            activa.encuadrar()
            texto = ""
        }
    }

    private func fila(_ l: Lugar) -> some View {
        HStack(spacing: 14) {
            Button { elegir(l) } label: {
                HStack(spacing: 14) {
                    Text(l.codigo).font(Tema.mono(16, .semibold)).frame(minWidth: 62, alignment: .leading)
                    Text(l.nombre).lineLimit(1).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if let a = lectura { Text("\(Int(Nav.distanciaNm(Punto(lat: a.lat, lon: a.lon), l.punto).rounded())) NM").font(Tema.mono(13)).foregroundStyle(.secondary) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !volando {
                Button { sumar(l) } label: { Image(systemName: "plus").font(.headline).foregroundStyle(Tema.cian).frame(width: 44, height: 36).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sumar \(l.codigo) a la ruta")
            }
        }
        .listRowBackground(Color.clear)
    }
}
