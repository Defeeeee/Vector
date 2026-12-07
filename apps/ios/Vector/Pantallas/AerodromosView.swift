import SwiftUI
import PDFKit

/// Aeródromos (0.8): buscar entre los del paquete de datos (anda sin señal) y abrir la ficha, que lee
/// la web: MADHEL y el AIP, los NOTAM en palabras simples, el METAR y el TAF leídos y, a quien tiene
/// acceso, las cartas Jeppesen.
struct AerodromosView: View {
    @ObservedObject private var datos = DatosParaVolar.shared
    @AppStorage("vector.aerodromosRecientes") private var recientesTexto = ""
    @State private var buscar = ""
    @State private var conCartas: [String] = []

    private var recientes: [String] { recientesTexto.split(separator: ",").map(String.init) }

    private var resultados: [DatosVuelo.Aerodromo] {
        let q = buscar.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard q.count >= 2, let todos = datos.datos?.aerodromos else { return [] }
        let qm = q.uppercased()
        let exactos = todos.filter { $0.icao == qm || $0.local == qm }
        let resto = todos.filter { a in
            !(a.icao == qm || a.local == qm) &&
            (a.icao.hasPrefix(qm) || a.local.hasPrefix(qm) ||
             a.nombre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(q))
        }
        return Array((exactos + resto).prefix(40))
    }

    var body: some View {
        List {
            if buscar.trimmingCharacters(in: .whitespaces).count < 2 {
                if !conCartas.isEmpty {
                    Section("Con cartas Jeppesen guardadas") {
                        ForEach(conCartas, id: \.self) { icao in
                            fila(icao: icao, local: aerodromo(icao)?.local, nombre: aerodromo(icao)?.nombre ?? "")
                        }
                    }
                }
                if recientes.isEmpty {
                    Section {
                        Text("Buscá por código OACI, por el de ANAC o por el nombre: SADF, FDO, San Fernando.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Recientes") {
                        ForEach(recientes, id: \.self) { icao in
                            fila(icao: icao, local: aerodromo(icao)?.local, nombre: aerodromo(icao)?.nombre ?? "")
                        }
                        .onDelete { i in
                            var r = recientes
                            r.remove(atOffsets: i)
                            recientesTexto = r.joined(separator: ",")
                        }
                    }
                }
            } else if resultados.isEmpty {
                ContentUnavailableView.search(text: buscar)
            } else {
                ForEach(resultados, id: \.icao) { a in fila(icao: a.icao, local: a.local, nombre: a.nombre) }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Aeródromos")
        .searchable(text: $buscar, placement: .navigationBarDrawer(displayMode: .always), prompt: "Código o nombre")
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
        .onAppear { conCartas = Sesion.aerodromosConJeppesen() }
        .navigationDestination(for: String.self) { icao in
            AerodromoView(icao: icao).onAppear { recordar(icao) }
        }
    }

    private func aerodromo(_ icao: String) -> DatosVuelo.Aerodromo? {
        datos.datos?.aerodromos.first { $0.icao == icao }
    }

    private func fila(icao: String, local: String?, nombre: String) -> some View {
        NavigationLink(value: icao) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(icao).font(Tema.mono(17, .semibold))
                    if let local, !local.isEmpty, local != icao {
                        Text(local).font(Tema.mono(12)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 64, alignment: .leading)
                Text(nombre.isEmpty ? "—" : nombre).lineLimit(2)
            }
        }
    }

    private func recordar(_ icao: String) {
        recientesTexto = ([icao] + recientes.filter { $0 != icao }).prefix(12).joined(separator: ",")
    }
}

/// La ficha de un aeródromo.
struct AerodromoView: View {
    let icao: String
    @EnvironmentObject var sesion: Sesion
    @State private var ficha: FichaAerodromo?
    @State private var error: String?
    @State private var cartas: [CartaJeppesen] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let f = ficha {
                    encabezado(f)
                    ClimaTarjeta(clima: f.clima, elevacionFt: f.elevacionFt)
                    NotamsTarjeta(notams: f.notams)
                    if !cartas.isEmpty { JeppesenTarjeta(icao: f.icao, cartas: cartas) }
                    if let d = f.ficha { DatosTarjeta(ficha: d) } else {
                        Tarjeta(titulo: "Ficha de MADHEL", icono: "building.2") {
                            Text("No se pudo consultar la ficha de ANAC. Probá de nuevo en un rato.").foregroundStyle(.secondary)
                        }
                    }
                } else if let error {
                    ContentUnavailableView("No se pudo abrir", systemImage: "wifi.exclamationmark", description: Text(error))
                    if !cartas.isEmpty { JeppesenTarjeta(icao: icao, cartas: cartas) }
                } else {
                    ProgressView("Leyendo la ficha…").frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Tema.noche)
        .navigationTitle(ficha == nil ? icao : "")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await cargar() }
        .task { await cargar() }
    }

    private func cargar() async {
        async let c = sesion.cartasJeppesen(icao)
        do {
            ficha = try await ClienteAerodromos.ficha(icao)
            error = nil
        } catch {
            if ficha == nil { self.error = error.localizedDescription }
        }
        cartas = await c
    }

    private func encabezado(_ f: FichaAerodromo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(f.icao).font(Tema.mono(34, .semibold))
                if let l = f.local, l != f.icao {
                    Text(l).font(Tema.mono(20)).foregroundStyle(.secondary)
                }
                Spacer()
                if let cat = f.clima?.categoria { CategoriaPildora(categoria: cat) }
            }
            Text(f.nombre).font(Tema.display(22))
            Text([f.ciudad, f.elevacionFt.map { "\(Formato.entero(Int($0))) ft" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

/// VFR, MVFR, IFR, LIFR con los colores de aviationweather.gov.
struct CategoriaPildora: View {
    let categoria: String
    var color: Color {
        switch categoria {
        case "VFR": return Tema.ok
        case "MVFR": return Tema.cian
        case "IFR": return Tema.mal
        case "LIFR": return Color(red: 0.85, green: 0.35, blue: 0.95)
        default: return .secondary
        }
    }
    var body: some View {
        Text(categoria)
            .font(.system(.subheadline, design: .monospaced).weight(.bold))
            .foregroundStyle(Tema.noche)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color, in: Capsule())
    }
}

private struct ClimaTarjeta: View {
    let clima: FichaAerodromo.Clima?
    let elevacionFt: Double?
    @State private var verCrudo = false

    var body: some View {
        Tarjeta(titulo: titulo, icono: "cloud.sun") {
            if let c = clima {
                VStack(alignment: .leading, spacing: 14) {
                    if let s = c.significado { Text(s).font(.headline) }
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                        GridRow {
                            Dato(nombre: "Viento", valor: c.viento ?? "Calma", detalle: c.vientoDetalle)
                            Dato(nombre: "Visibilidad", valor: c.visibilidad ?? "—")
                        }
                        GridRow {
                            Dato(nombre: "Nubes", valor: c.nubes ?? "—", detalle: c.techoFt.map { "Techo \(Formato.entero($0)) ft" })
                            Dato(nombre: "QNH", valor: c.qnhHpa.map { "\(Int($0)) hPa" } ?? "—")
                        }
                        GridRow {
                            Dato(nombre: "Temp / rocío", valor: temp(c))
                            Dato(nombre: "Altitud densidad", valor: c.densidadFt.map { "\(Formato.entero($0)) ft" } ?? "—")
                        }
                    }
                    if !c.tiempo.isEmpty {
                        Text(c.tiempo.joined(separator: " · ")).foregroundStyle(Tema.aviso)
                    }
                    if !c.cabeceras.isEmpty { cabeceras(c.cabeceras) }
                    else if !c.pistasConocidas { Text("No tenemos las pistas de este aeródromo para cruzar el viento.").font(.footnote).foregroundStyle(.secondary) }
                    if let obs = c.observadoEn.flatMap(Formato.iso) {
                        Text("Observado \(Formato.hace(obs))").font(.footnote).foregroundStyle(obs.timeIntervalSinceNow < -5400 ? Tema.aviso : .secondary)
                    }
                    if !c.franjas.isEmpty { franjas(c.franjas) }
                    DisclosureGroup("METAR y TAF", isExpanded: $verCrudo) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(c.metar)
                            if let t = c.taf { Text(t) }
                        }
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                    }
                    .tint(Tema.cian)
                    Text("La categoría es la de aviationweather.gov, no los mínimos de la RAAC 91.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("No hay METAR de este aeródromo ni de una estación cercana.").foregroundStyle(.secondary)
            }
        }
    }

    private var titulo: String {
        guard let e = clima?.estacion else { return "El tiempo" }
        return "El tiempo en \(e.icao), a \(e.distanciaNm) NM"
    }

    private func temp(_ c: FichaAerodromo.Clima) -> String {
        guard let t = c.tempC else { return "—" }
        return c.rocioC.map { "\(Int(t))° / \(Int($0))°" } ?? "\(Int(t))°"
    }

    private func cabeceras(_ lista: [FichaAerodromo.Clima.Cabecera]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Viento en cada cabecera").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(lista.enumerated()), id: \.element) { i, cab in
                HStack {
                    Text(cab.nombre).font(.system(.body, design: .monospaced).weight(.bold)).frame(width: 40, alignment: .leading)
                    Image(systemName: cab.frente >= 0 ? "arrow.down" : "arrow.up").foregroundStyle(cab.frente >= 0 ? Tema.ok : Tema.aviso)
                    Text(cab.frente >= 0 ? "\(cab.frente) kt de frente" : "\(-cab.frente) kt de cola")
                    Spacer()
                    Text("\(cab.cruzado) kt cruzado\(cab.cruzadoRafaga.map { " (\($0))" } ?? "")")
                        .foregroundStyle(.secondary)
                    if i == 0 { Image(systemName: "checkmark.circle.fill").foregroundStyle(Tema.cian) }
                }
                .font(.subheadline)
            }
        }
    }

    private func franjas(_ lista: [FichaAerodromo.Clima.Franja]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pronóstico (TAF), hora argentina").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(lista, id: \.self) { f in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(f.desde)–\(f.hasta)").font(.system(.footnote, design: .monospaced))
                        Text(f.como).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(width: 104, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text([f.viento, f.visibilidad, f.nubes].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote)
                        if !f.tiempo.isEmpty { Text(f.tiempo.joined(separator: " · ")).font(.caption).foregroundStyle(Tema.aviso) }
                    }
                    Spacer(minLength: 0)
                    if let cat = f.categoria {
                        Circle().fill(CategoriaPildora(categoria: cat).color).frame(width: 8, height: 8).padding(.top, 5)
                    }
                }
            }
        }
    }
}

private struct Dato: View {
    let nombre: String
    let valor: String
    var detalle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(nombre).font(.caption).foregroundStyle(.secondary)
            Text(valor).font(.body.weight(.semibold))
            if let detalle { Text(detalle).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NotamsTarjeta: View {
    let notams: FichaAerodromo.Notams
    var body: some View {
        Tarjeta(titulo: titulo, icono: "exclamationmark.bubble") {
            if let items = notams.items {
                if items.isEmpty {
                    Text("No hay NOTAM vigentes para este aeródromo.").foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, n in
                            if i > 0 { Divider().padding(.vertical, 10) }
                            NotamFila(notam: n)
                        }
                    }
                }
                if let fuente = textoFuente { Text(fuente).font(.caption).foregroundStyle(.secondary) }
            } else {
                Text("No se pudieron consultar los NOTAM. Eso no quiere decir que no haya: probá de nuevo antes de volar.")
                    .foregroundStyle(Tema.aviso)
            }
        }
    }
    private var titulo: String {
        guard let n = notams.items?.count, n > 0 else { return "NOTAM" }
        return n == 1 ? "1 NOTAM" : "\(n) NOTAM"
    }
    private var textoFuente: String? {
        guard let c = notams.capturadoEn.flatMap(Formato.iso) else { return nil }
        let rel = Formato.hace(c)
        return notams.fuente == "descarga" ? "De la descarga de ANAC, verificada \(rel)." : "Consultados a ANAC \(rel)."
    }
}

private struct NotamFila: View {
    let notam: FichaAerodromo.Notams.Item
    @State private var original = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if let s = notam.simple, s.relevante { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tema.aviso) }
                Text(notam.simple?.titulo ?? "NOTAM \(notam.codigo)").font(.subheadline.weight(.semibold))
                Spacer()
                Text(notam.codigo).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            if let s = notam.simple {
                ForEach(s.detalle, id: \.self) { Text($0).font(.footnote) }
                if let h = s.horario { Label(h, systemImage: "clock").font(.footnote).foregroundStyle(.secondary) }
            }
            if notam.simple == nil || original {
                Text(notam.original).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            }
            if notam.simple != nil {
                Button(original ? "Ocultar el original" : "Ver el original") { original.toggle() }
                    .font(.footnote).tint(Tema.cian)
            }
        }
    }
}

private struct DatosTarjeta: View {
    let ficha: FichaAerodromo.Ficha
    @State private var normas = false
    var body: some View {
        Tarjeta(titulo: "Ficha de MADHEL", icono: "building.2") {
            VStack(alignment: .leading, spacing: 12) {
                Text([ficha.uso, ficha.control, ficha.estado].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                lista("Pistas", ficha.pistas)
                lista("Radio", ficha.radio)
                if !ficha.combustible.isEmpty { campo("Combustible", ficha.combustible) }
                if !ficha.fir.isEmpty { campo("FIR", ficha.fir) }
                if !ficha.telefonos.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Teléfonos").font(.caption).foregroundStyle(.secondary)
                        ForEach(ficha.telefonos, id: \.self) { t in
                            if let u = URL(string: "tel:" + t.filter { $0.isNumber || $0 == "+" }) {
                                Link(t, destination: u).tint(Tema.cian)
                            } else { Text(t) }
                        }
                    }
                }
                if !ficha.normasParticulares.isEmpty {
                    DisclosureGroup("Normas particulares", isExpanded: $normas) {
                        Text(ficha.normasParticulares).font(.footnote).padding(.top, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .tint(Tema.cian)
                }
                if !ficha.cartas.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cartas del AIP" + (ficha.aip.map { " · \($0.edicion)" } ?? "")).font(.caption).foregroundStyle(.secondary)
                        ForEach(ficha.cartas, id: \.self) { c in
                            if let u = URL(string: c.url) {
                                Link(destination: u) {
                                    Label("\(c.letra) · \(c.titulo)", systemImage: "doc.richtext")
                                }
                                .tint(Tema.cian)
                            }
                        }
                    }
                }
            }
        }
    }
    private func campo(_ n: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n).font(.caption).foregroundStyle(.secondary)
            Text(v)
        }
    }
    @ViewBuilder private func lista(_ n: String, _ v: [String]) -> some View {
        if !v.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(n).font(.caption).foregroundStyle(.secondary)
                ForEach(v, id: \.self) { Text($0).font(.system(.subheadline, design: .monospaced)) }
            }
        }
    }
}

private struct JeppesenTarjeta: View {
    let icao: String
    let cartas: [CartaJeppesen]
    @EnvironmentObject var sesion: Sesion
    @State private var guardadas: Set<String> = []
    @State private var bajando: Int?
    @State private var fallaron = 0

    var body: some View {
        Tarjeta(titulo: "Cartas Jeppesen", icono: "map") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Dictionary(grouping: cartas, by: \.categoria).sorted { $0.key < $1.key }, id: \.key) { cat, lista in
                    Text(cat).font(.caption).foregroundStyle(.secondary)
                    ForEach(lista) { c in
                        NavigationLink {
                            CartaJeppesenView(icao: icao, carta: c).onDisappear { leer() }
                        } label: {
                            HStack {
                                Image(systemName: "doc.text").foregroundStyle(Tema.cian)
                                Text(c.titulo).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                Spacer()
                                if guardadas.contains(c.id) {
                                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Tema.ok)
                                        .accessibilityLabel("Guardada")
                                }
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                let faltan = cartas.filter { !guardadas.contains($0.id) }
                if let n = bajando {
                    ProgressView(value: Double(n), total: Double(cartas.count)) {
                        Text("Guardando \(n) de \(cartas.count)…").font(.footnote)
                    }
                    .tint(Tema.cian)
                } else if !faltan.isEmpty {
                    Button {
                        Task { await guardarTodas(faltan) }
                    } label: {
                        Label(faltan.count == cartas.count ? "Guardar las \(cartas.count) para volar sin señal" : "Guardar las \(faltan.count) que faltan",
                              systemImage: "arrow.down.circle")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Tema.cian)
                    .foregroundStyle(Tema.noche)
                } else {
                    Label("Todas guardadas en el teléfono: se abren sin señal.", systemImage: "checkmark.circle.fill")
                        .font(.footnote).foregroundStyle(Tema.ok)
                }
                if fallaron > 0 {
                    Text("\(fallaron) no se pudieron bajar. Probá de nuevo con señal.").font(.footnote).foregroundStyle(Tema.aviso)
                }
            }
        }
        .onAppear(perform: leer)
    }

    private func leer() {
        guardadas = Set(cartas.filter { Sesion.jeppesenGuardada(icao, $0) }.map(\.id))
    }

    private func guardarTodas(_ lista: [CartaJeppesen]) async {
        fallaron = 0
        bajando = 0
        for (i, c) in lista.enumerated() {
            bajando = i
            if (try? await sesion.pdfJeppesen(icao, c)) == nil { fallaron += 1 }
        }
        bajando = nil
        leer()
    }
}

/// Una carta Jeppesen a pantalla completa, con PDFKit (zoom y desplazamiento nativos).
struct CartaJeppesenView: View {
    let icao: String
    let carta: CartaJeppesen
    @EnvironmentObject var sesion: Sesion
    @State private var archivo: URL?
    @State private var error: String?

    var body: some View {
        Group {
            if let archivo {
                VistaPDF(url: archivo).ignoresSafeArea(edges: .bottom)
            } else if let error {
                ContentUnavailableView("No se pudo abrir la carta", systemImage: "doc.questionmark", description: Text(error))
            } else {
                ProgressView("Bajando la carta…")
            }
        }
        .navigationTitle(carta.titulo)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { archivo = try await sesion.pdfJeppesen(icao, carta) } catch { self.error = error.localizedDescription }
        }
    }
}

struct VistaPDF: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = UIColor(Tema.noche)
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {
        if v.document?.documentURL != url { v.document = PDFDocument(url: url) }
    }
}
