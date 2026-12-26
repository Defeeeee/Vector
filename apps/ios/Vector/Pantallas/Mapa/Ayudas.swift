import SwiftUI

// Lo que se ve de las ayudas de la 0.15: el circuito en la ficha del aeródromo, cuándo bajar y los ajustes.

/// El circuito para la cabecera que da el viento, o la que elija el piloto.
struct CircuitoDelAerodromo: View {
    let aerodromo: DatosVuelo.Aerodromo
    let verEnElMapa: () -> Void
    @ObservedObject private var ayudas = AyudasDeVuelo.shared
    @ObservedObject private var tiempo = TiempoEnElMapa.shared
    @ObservedObject private var datos = DatosParaVolar.shared

    var body: some View {
        let a = aerodromo, cabeceras = Circuito.cabeceras(a), elegida = ayudas.cabecera(a)
        if !cabeceras.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Rotulo("Circuito de tránsito")
                HStack(spacing: 18) {
                    ForEach(cabeceras, id: \.nombre) { c in
                        let si = c.nombre == elegida
                        Button { ayudas.elegidas[a.codigo] = c.nombre } label: {
                            Text(c.nombre).font(Tema.mono(18, .semibold)).foregroundStyle(si ? .white : .secondary)
                                .frame(minWidth: 40, minHeight: 40)
                                .overlay(alignment: .bottom) { Rectangle().fill(si ? Tema.cian : .clear).frame(height: 2) }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Pista \(c.nombre)").accessibilityAddTraits(si ? .isSelected : [])
                    }
                }
                Text(viento(a)).font(.footnote).foregroundStyle(.secondary)
                if let c = ayudas.circuito(a) { detalle(c, a) }
            }
        }
    }

    @ViewBuilder
    private func detalle(_ c: Circuito, _ a: DatosVuelo.Aerodromo) -> some View {
        let v = datos.catalogo.variacionW(cerca: Punto(lat: a.lat, lon: a.lon))
        let r: (Double) -> String = { t in Planilla.rumbo(v.map { Nav.aMagnetico(t, $0) } ?? t) }
        if let lado = c.lado, let basica = c.basicaT {
            Text(lado == .izquierda ? "Por izquierda" : "Por derecha").font(.title3.weight(.bold))
            HStack(alignment: .top, spacing: 0) {
                dato("INICIAL", r(c.inicialT)); dato("BÁSICA", r(basica)); dato("FINAL", r(c.rumboT))
                dato("ALTITUD", c.altitudFt.map { "\(Formato.entero(Int($0)))" } ?? "—")
            }
        } else {
            Text("Publica un circuito propio que Vector no pudo leer: vale el texto de abajo.").font(.subheadline.weight(.semibold)).foregroundStyle(Tema.aviso)
        }
        Text(altura(c)).font(.footnote).foregroundStyle(.secondary)
        Text(c.texto.map { "\(c.fuente): \($0)" } ?? "Ni el AIP ni MADHEL publican otra cosa: virajes a la izquierda (\(c.fuente)).")
            .font(.footnote).foregroundStyle(c.texto == nil ? Color.secondary : .white).fixedSize(horizontal: false, vertical: true)
        if a.controlado == true { Text("Es controlado: vale lo que diga la torre.").font(.footnote.weight(.semibold)) }
        if c.lado != nil {
            Button(action: verEnElMapa) {
                Label("Verlo en el mapa", systemImage: "scope").font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func altura(_ c: Circuito) -> String {
        let sobre = "\(Formato.entero(Int(c.alturaAglFt))) ft sobre el terreno"
        let que = c.alturaPublicada ? "\(sobre), publicado." : c.alturaMaxFt == c.alturaAglFt ? "\(sobre): el máximo publicado." : "\(sobre): es la que usás vos, no una publicada."
        let max = c.alturaMaxFt.flatMap { $0 == c.alturaAglFt ? nil : " Máximo publicado: \(Formato.entero(Int($0))) ft." } ?? ""
        return que + max + (c.elevacionFt == nil ? " Sin la elevación no se sabe la altitud." : "") + (datos.catalogo.variacionW(cerca: Punto(lat: aerodromo.lat, lon: aerodromo.lon)) == nil ? " Rumbos verdaderos." : " Rumbos magnéticos, aproximados.")
    }

    private func viento(_ a: DatosVuelo.Aerodromo) -> String {
        guard let (e, nm) = tiempo.cerca(Punto(lat: a.lat, lon: a.lon), nm: 30), e.vigente, let v = e.viento else { return "Sin un METAR vigente cerca: elegí la cabecera." }
        let de = nm < 3 ? "" : " (METAR de \(e.icaoId), a \(Int(nm.rounded())) NM)"
        guard let x = Circuito.porViento(a, de: v.de, kt: v.kt) else { return "\(e.vientoTexto ?? "Sin viento")\(de): elegí la cabecera." }
        return "\(e.vientoTexto ?? "")\(de): de frente en la \(x.cabecera), \(Int(x.frente.rounded())) kt, con \(Int(x.cruzado.rounded())) cruzado."
    }

    private func dato(_ r: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(r).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
            Text(v).font(Tema.numero(20, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Lo que carga el piloto para las ayudas en vuelo. Vector no trae números de ningún avión.
struct AjustesDeNavegacion: View {
    let avionId: String?
    var nombre: String?
    @ObservedObject private var ayudas = AyudasDeVuelo.shared

    private func campo(_ k: WritableKeyPath<Planeo.Avion, Double>, _ id: String) -> Binding<Double?> {
        Binding(get: { ayudas.planeos[id].flatMap { $0[keyPath: k] > 0 ? $0[keyPath: k] : nil } },
                set: { var a = ayudas.planeos[id] ?? .init(); a[keyPath: k] = $0 ?? 0; ayudas.planeos[id] = a })
    }

    var body: some View {
        List {
            Section {
                if let id = avionId {
                    LabeledContent("Relación (9 a 1 = 9)") { TextField("9,0", value: campo(\.relacion, id), format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).font(Tema.numero(18)) }
                    LabeledContent("Mejor planeo, kt") { TextField("65", value: campo(\.velocidadKt, id), format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).font(Tema.numero(18)) }
                    if let p = ayudas.planeos[id], !p.sirve, p.relacion > 0 || p.velocidadKt > 0 {
                        Text("Faltan los dos números, o alguno no parece de un avión: entre 3 y 60, y entre 30 y 150 kt.").font(.footnote).foregroundStyle(Tema.aviso)
                    }
                } else { Text("Elegí un avión en la ruta para cargar su planeo.").foregroundStyle(.secondary) }
            } header: { Rotulo("Planeo" + (nombre.map { " del \($0)" } ?? "")) } footer: {
                Text("Copialos del manual de tu avión. Con eso el mapa muestra hasta dónde llegás sin motor y «Más cercano» dice a cuáles llegás. Descuenta el terreno y el viento del plan; no cuenta el viraje ni los obstáculos.").font(.footnote).foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
            Section {
                Stepper(value: $ayudas.fpm, in: 200...1500, step: 100) { LabeledContent("Bajo a", value: "\(Int(ayudas.fpm)) ft/min") }
            } header: { Rotulo("Bajada") } footer: { Text("Vector avisa cuándo empezar a bajar para llegar a la altura del circuito 3 NM antes del destino.").font(.footnote).foregroundStyle(.secondary) }
            .listRowBackground(Color.clear)
            Section {
                Stepper(value: $ayudas.alturaCircuito, in: 500...1500, step: 100) { LabeledContent("Altura de circuito", value: "\(Formato.entero(Int(ayudas.alturaCircuito))) ft") }
            } header: { Rotulo("Circuito") } footer: { Text("Sobre el terreno, donde no hay una publicada. Si el aeródromo publica una altura o un máximo, vale eso.").font(.footnote).foregroundStyle(.secondary) }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Tema.noche)
        .navigationTitle("Planeo, bajada y circuito")
        .navigationBarTitleDisplayMode(.inline)
    }
}
