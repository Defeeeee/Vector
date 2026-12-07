import CoreLocation
import MapKit
import SwiftUI

/// El Mapa para preparar el vuelo (plan 12, 0.6): la ruta escrita, sus tramos con tiempo y
/// combustible según el avión del Hangar, el mínimo para salir de la RAAC 91.151, las capas (las
/// cartas del AIP y los espacios aéreos), las rutas guardadas y "guardar las cartas para volar
/// sin señal". "Volar esta ruta" la pasa a Volar.
struct MapaView: View {
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var datos = DatosParaVolar.shared
    let irAVolar: () -> Void

    @AppStorage("vector.rutaParaVolar") private var rutaParaVolar = ""
    @AppStorage("vector.avionParaVolar") private var avionParaVolar = ""
    @AppStorage("vector.mapa.carta") private var cartaElegida = ""
    @AppStorage("vector.mapa.espacios") private var verEspacios = true
    @State private var texto = ""
    @State private var resuelta: RutaEscrita.Resultado?
    @State private var buscando = false
    @State private var aviones: [Avion] = []
    @State private var avionId: String?
    @State private var noche = false
    @State private var guardadas: [RutaGuardada] = []
    @State private var nombreNuevo = ""
    @State private var pidiendoNombre = false
    @State private var bajando: (Int, Int)?
    @State private var bajadas: Int?
    @State private var error: String?
    @State private var seguir = false
    @State private var distancia: Double = 60_000
    @State private var encuadre = 0
    @StateObject private var aqui = UbicacionMientrasSeVe()
    @EnvironmentObject var grabador: Grabador
    @EnvironmentObject var navegacion: Navegacion
    @FocusState private var escribiendo: Bool

    private var avion: Avion? { aviones.first { $0.id == avionId } }
    private var carta: DatosVuelo.Carta? { datos.datos?.cartas?.capas.first { $0.id == cartaElegida } }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                MapaVector(ruta: resuelta?.puntos ?? [], avion: grabador.estado == .quieto ? aqui.posicion : nil, carta: carta, airac: datos.datos?.cartas?.airac ?? "",
                           espacios: verEspacios ? (datos.datos?.espacios ?? []) : [],
                           seguir: $seguir, distancia: $distancia, encuadre: encuadre)
                    .ignoresSafeArea(edges: .top)
                    .onAppear { aqui.prender() }
                    .onDisappear { aqui.apagar() }
                MenuCapas(cartaElegida: $cartaElegida, verEspacios: $verEspacios, capas: datos.datos?.cartas?.capas ?? [])
                    .padding(12)
            }
            .frame(maxHeight: .infinity)

            List {
                Section {
                    HStack {
                        TextField("Ruta, por ejemplo SADF SADM", text: $texto)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .focused($escribiendo)
                            .submitLabel(.search)
                            .onSubmit { Task { await resolver() } }
                        if buscando { ProgressView() } else if !texto.isEmpty {
                            Button { Task { await resolver() } } label: { Image(systemName: "arrow.right.circle.fill").font(.title2) }
                        }
                    }
                    Picker("Avión", selection: $avionId) {
                        Text("Sin elegir").tag(String?.none)
                        ForEach(aviones.filter { $0.is_simulator != true }) { a in
                            Text([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")).tag(Optional(a.id))
                        }
                    }
                } footer: {
                    if let r = resuelta, !r.sinUbicar.isEmpty {
                        Text("No ubiqué \(r.sinUbicar.joined(separator: ", ")).").foregroundStyle(Tema.aviso)
                    }
                }
                .listRowBackground(Tema.tarjeta)

                if let r = resuelta, r.puntos.count > 1 {
                    TramosSeccion(puntos: r.puntos, variacionW: r.variacionW, avion: avion, noche: $noche,
                                  reserva: datos.datos?.reservaVfr)

                    Section {
                        Button {
                            rutaParaVolar = texto
                            avionParaVolar = avionId ?? ""
                            irAVolar()
                        } label: { Label("Volar esta ruta", systemImage: "location.north.line.fill") }
                        Button { nombreNuevo = r.puntos.first.map { "\($0.codigo)–\(r.puntos.last!.codigo)" } ?? ""; pidiendoNombre = true } label: {
                            Label("Guardar la ruta", systemImage: "bookmark")
                        }
                        if let cartas = datos.datos?.cartas {
                            Button { Task { await bajarCartas(cartas, r.puntos) } } label: {
                                if let (hechas, total) = bajando {
                                    Label("Guardando las cartas… \(hechas) de \(total)", systemImage: "arrow.down.circle")
                                } else if let n = bajadas {
                                    Label("\(n) teselas de las cartas guardadas para volar sin señal", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(Tema.ok)
                                } else {
                                    Label("Guardar las cartas para volar sin señal", systemImage: "arrow.down.circle")
                                }
                            }
                            .disabled(bajando != nil)
                        }
                    } footer: {
                        Text("Las cartas son las del AIP (ciclo \(datos.datos?.cartas?.airac ?? "—")) a lo largo de la ruta, 5 NM a cada lado.")
                    }
                    .listRowBackground(Tema.tarjeta)
                }

                Section {
                    NavigationLink { PlanesView() } label: { Label("Planes de vuelo", systemImage: "doc.text") }
                }
                .listRowBackground(Tema.tarjeta)

                if !guardadas.isEmpty {
                    Section("Tus rutas") {
                        ForEach(guardadas) { g in
                            Button {
                                texto = g.ruta
                                if let a = g.aircraft_id { avionId = a }
                                Task { await resolver() }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.nombre).foregroundStyle(.primary)
                                    Text(g.ruta).font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { i in
                            let ids = i.map { guardadas[$0].id }
                            guardadas.remove(atOffsets: i)
                            Task { for id in ids { await sesion.borrarRuta(id) } }
                        }
                    }
                    .listRowBackground(Tema.tarjeta)
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal) }
                        .listRowBackground(Tema.tarjeta)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(maxHeight: .infinity)
        }
        .background(Tema.noche)
        .navigationTitle("Mapa")
        .toolbar(.hidden, for: .navigationBar)
        .alert("Guardar la ruta", isPresented: $pidiendoNombre) {
            TextField("Nombre", text: $nombreNuevo)
            Button("Guardar") { Task { await guardar() } }
            Button("Cancelar", role: .cancel) {}
        }
        .task {
            aviones = (try? await sesion.aviones()) ?? []
            if avionId == nil, aviones.filter({ $0.is_simulator != true }).count == 1 {
                avionId = aviones.first { $0.is_simulator != true }?.id
            }
            guardadas = (try? await sesion.rutasGuardadas()) ?? []
            await abrirPendiente()
            #if DEBUG
            // Para las capturas con `simctl`: VECTOR_MAPA_RUTA="SADF SAAK".
            if texto.isEmpty, let r = Config.desarrollo("VECTOR_MAPA_RUTA") {
                texto = r
                cartaElegida = Config.desarrollo("VECTOR_MAPA_CARTA") ?? cartaElegida
                await resolver()
            }
            #endif
        }
    }

    /// "Abrir en el Mapa" desde un plan de vuelo: la ruta y el avión del plan. La pila del Mapa se rehace
    /// (`Navegacion.reinicioMapa`), así que la lee el Mapa nuevo al aparecer; si la mirara también el
    /// viejo con `onChange`, se la llevaría antes de desaparecer.
    private func abrirPendiente() async {
        guard let r = navegacion.rutaParaMapa else { return }
        navegacion.rutaParaMapa = nil
        texto = r.ruta
        if let a = r.avionId { avionId = a }
        await resolver()
    }

    private func resolver() async {
        escribiendo = false
        let t = texto.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { resuelta = nil; return }
        buscando = true
        defer { buscando = false }
        bajadas = nil
        resuelta = await RutaEscrita.resolver(t, datos: datos.datos)
        encuadre += 1
    }

    private func guardar() async {
        error = nil
        do {
            try await sesion.guardarRuta(nombre: nombreNuevo, ruta: texto.uppercased(), avionId: avionId)
            guardadas = (try? await sesion.rutasGuardadas()) ?? guardadas
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func bajarCartas(_ cartas: DatosVuelo.Cartas, _ puntos: [PuntoRuta]) async {
        bajando = (0, 1)
        let n = await CapaCarta.guardarParaVolar(cartas, puntos.map(\.punto)) { hechas, total in bajando = (hechas, total) }
        bajando = nil
        bajadas = n
    }
}

/// Los tramos con distancia, rumbo, tiempo y litros, los totales y el mínimo para salir.
private struct TramosSeccion: View {
    let puntos: [PuntoRuta]
    let variacionW: Double?
    let avion: Avion?
    @Binding var noche: Bool
    let reserva: DatosVuelo.ReservaVfr?

    var body: some View {
        let tas = avion?.cruise_tas_kt ?? 0
        let consumo = avion?.fuel_burn_lph ?? 0
        let tramos = (1..<puntos.count).map { i in
            (desde: puntos[i - 1], hasta: puntos[i], nm: Nav.distanciaNm(puntos[i - 1].punto, puntos[i].punto),
             rumboT: Nav.rumboVerdadero(puntos[i - 1].punto, puntos[i].punto))
        }
        let total = tramos.reduce(0) { $0 + $1.nm }
        let minutos = tas > 0 ? total / tas * 60 : 0
        Section {
            ForEach(Array(tramos.enumerated()), id: \.offset) { _, t in
                let rumbo = variacionW.map { Nav.aMagnetico(t.rumboT, $0) } ?? t.rumboT
                HStack {
                    Text("\(t.desde.nombre == "Posición" ? "Posición" : t.desde.codigo) → \(t.hasta.codigo)").font(.subheadline.weight(.semibold))
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(Aviso.nmCorto(t.nm)) NM · \(String(format: "%03d", Int(rumbo.rounded()) % 360))\(variacionW == nil ? "°V" : "°M")")
                            .font(Tema.numero(15))
                        if tas > 0 {
                            Text(Ruta.duracionCorta(t.nm / tas * 60) + (consumo > 0 ? " · \(Int((t.nm / tas * consumo).rounded())) L" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            LabeledContent("Total", value: "\(Aviso.nmCorto(total)) NM" + (tas > 0 ? " · \(Ruta.duracionCorta(minutos))" : ""))
                .font(.subheadline.weight(.semibold))
        } header: {
            Text("Tramos")
        } footer: {
            if tas == 0 { Text("Cargá la velocidad de crucero del avión en el Hangar para ver el tiempo y el combustible.") }
            else { Text("A \(Int(tas)) kt de TAS, sin viento.") }
        }
        .listRowBackground(Tema.tarjeta)

        if tas > 0, consumo > 0, let reserva {
            let reservaMin = noche ? reserva.nocturnoMin : reserva.diurnoMin
            let vuelo = minutos / 60 * consumo
            let deReserva = reservaMin / 60 * consumo
            Section {
                Toggle("Vuelo nocturno", isOn: $noche).tint(Tema.cian)
                LabeledContent("Vuelo", value: "\(Int(vuelo.rounded())) L")
                LabeledContent("Reserva (\(Int(reservaMin)) min)", value: "\(Int(deReserva.rounded())) L")
                LabeledContent("Mínimo para salir", value: "\(Int((vuelo + deReserva).rounded(.up))) L")
                    .font(.headline)
            } header: {
                Text("Combustible")
            } footer: {
                Text("Según la \(reserva.fuente): llegar al destino y \(Int(reserva.diurnoMin)) min más de día, \(Int(reserva.nocturnoMin)) de noche. Sin viento, rodaje, alternativa ni demoras: es el mínimo, no lo recomendable.")
            }
            .listRowBackground(Tema.tarjeta)
        }
    }
}

/// Qué carta del AIP se ve debajo y si se dibujan los espacios aéreos.
private struct MenuCapas: View {
    @Binding var cartaElegida: String
    @Binding var verEspacios: Bool
    let capas: [DatosVuelo.Carta]

    var body: some View {
        Menu {
            Picker("Carta", selection: $cartaElegida) {
                Text("Sin carta").tag("")
                ForEach(capas) { c in Text(c.nombre).tag(c.id) }
            }
            Toggle("Espacios aéreos", isOn: $verEspacios)
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}


/// Dónde está el teléfono, **sólo mientras el Mapa está a la vista y la app adelante**: sin sesión
/// de fondo, y se apaga al cambiar de pestaña. Grabando, la posición es la del `Grabador`.
@MainActor
final class UbicacionMientrasSeVe: ObservableObject {
    @Published private(set) var posicion: (lat: Double, lon: Double, rumbo: Double?)?
    private var tarea: Task<Void, Never>?

    func prender() {
        guard tarea == nil else { return }
        tarea = Task { [weak self] in
            do {
                for try await u in CLLocationUpdate.liveUpdates() {
                    guard let self, !Task.isCancelled else { break }
                    if let l = u.location, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 500 {
                        self.posicion = (l.coordinate.latitude, l.coordinate.longitude, l.course >= 0 ? l.course : nil)
                    }
                }
            } catch {}
        }
    }

    func apagar() {
        tarea?.cancel()
        tarea = nil
    }
}
