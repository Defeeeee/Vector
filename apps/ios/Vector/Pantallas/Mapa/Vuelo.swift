import MapKit
import SwiftUI

// Lo de antes, durante y después del vuelo que se abre desde el Mapa.

/// Empezar a grabar con la ruta del Mapa: el avión, si se comparte, y listo.
struct EmpezarVuelo: View {
    let aviones: [Avion]
    @EnvironmentObject var grabador: Grabador
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var activa = RutaActiva.shared
    @Environment(\.dismiss) private var cerrar
    @State private var compartir = false
    @State private var activos: [SeguimientoActivo] = []
    /// nil = un link nuevo para este vuelo.
    @State private var adoptar: SeguimientoActivo?
    @State private var empezando = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Ruta", value: activa.ruta.vacia ? "Sin ruta" : activa.puntos.map(Planilla.nombreCorto).joined(separator: " → "))
                    Picker("Avión", selection: $activa.avionId) {
                        Text("Sin elegir").tag(String?.none)
                        ForEach(aviones) { a in Text([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")).tag(Optional(a.id)) }
                    }
                } footer: {
                    if activa.ruta.vacia { Text("Podés salir sin ruta y armarla en el aire, tocando el mapa.") }
                }
                .listRowBackground(Color.clear)

                Section {
                    Toggle("Compartir el vuelo en vivo", isOn: $compartir).tint(Tema.cian)
                    if compartir, !activos.isEmpty {
                        Picker("Link", selection: $adoptar) {
                            Text("Uno nuevo para este vuelo").tag(SeguimientoActivo?.none)
                            ForEach(activos) { a in Text(a.ruta.isEmpty ? "Link abierto" : a.ruta).tag(Optional(a)) }
                        }
                    }
                } footer: {
                    if compartir { Text("Te damos un link para que tu familia vea el avión en el mapa, sin cuenta. Se ve tu nombre de pila, la ruta y el tipo de avión; la matrícula, no.") }
                }
                .listRowBackground(Color.clear)

                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.mal).listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Tema.noche)
            .navigationTitle("Volar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } } }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button { Task { await empezar() } } label: {
                        ZStack {
                            Text("Empezar el vuelo").opacity(empezando ? 0 : 1)
                            if empezando { ProgressView().tint(Tema.noche) }
                        }
                        .font(.headline).foregroundStyle(Tema.noche)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Tema.cian, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(empezando)
                    Text("Graba con el teléfono bloqueado. Es ayuda VFR con el GPS: manda lo que ves afuera, la carta y el altímetro.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(20)
                .background(Tema.noche)
            }
        }
        .presentationDetents([.medium, .large])
        .task { activos = (try? await sesion.seguimientosActivos()) ?? [] }
    }

    private func empezar() async {
        error = nil
        empezando = true
        defer { empezando = false }
        let avion = aviones.first { $0.id == activa.avionId }
        let ruta = activa.ruta.texto
        var link: Grabador.Compartido?
        if compartir {
            if let a = adoptar { link = .init(id: a.id, token: a.token) } else {
                do {
                    let c = try await sesion.crearSeguimiento(ruta: ruta, puntos: activa.puntos, avion: avion)
                    link = .init(id: c.id, token: c.token)
                } catch {
                    self.error = "No se pudo crear el link: \(error.localizedDescription) Podés volar sin compartir."
                    return
                }
            }
        }
        // Para no verse a sí mismo como tráfico.
        UserDefaults.standard.set(avion?.registration, forKey: "vector.matriculaVolando")
        activa.grabador = grabador
        cerrar()
        grabador.empezar(ruta: ruta, avionId: activa.avionId, compartir: link, resuelta: activa.ruta.vacia ? nil : activa.resuelta)
    }
}

/// "Más" en vuelo: la checklist, los cronómetros, el modo noche y el link.
struct MasEnVuelo: View {
    let avion: Avion?
    @EnvironmentObject var grabador: Grabador
    @Environment(\.dismiss) private var cerrar
    @AppStorage("vector.modoNoche") private var modoNoche = false
    @AppStorage(Cabina.clave) private var cabina = false
    @ObservedObject private var voz = Voz.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle(isOn: $cabina) { Label("Modo cabina", systemImage: "rectangle.expand.vertical") }.tint(Tema.cian)
                        .onChange(of: cabina) { if cabina { cerrar() } }
                    Toggle(isOn: $voz.prendida) { Label("Avisos por voz", systemImage: "waveform") }.tint(Tema.cian)
                    Button { voz.decir("Así suenan los avisos. En 3 millas entrás a la A T Z San Fernando. Torre San Fernando, uno uno nueve decimal cero.", aunqueEsteApagada: true) } label: { Label("Escuchar una prueba", systemImage: "speaker.wave.2") }
                } footer: { Text("La voz dice los espacios aéreos adelante, los cambios de frecuencia y el próximo punto. Sale por el auricular Bluetooth si está conectado.") }
                .listRowBackground(Color.clear)
                Section {
                    NavigationLink { ChecklistsView().navigationTitle("Checklists") } label: { Label("Checklists", systemImage: "checklist") }
                    NavigationLink { AerodromosView() } label: { Label("Aeródromos", systemImage: "airplane.departure") }
                    NavigationLink { PlanesView() } label: { Label("Planes de vuelo", systemImage: "doc.text") }
                    Toggle(isOn: $modoNoche) { Label("Modo noche", systemImage: "moon.fill") }.tint(Tema.cian)
                }
                .listRowBackground(Color.clear)
                Section {
                    Button { grabador.arrancarTramo() } label: { Label(grabador.tramoDesde == nil ? "Arrancar el tramo" : "Reiniciar el tramo", systemImage: "stopwatch") }
                    if grabador.tramoDesde != nil { Button(role: .destructive) { grabador.pararTramo() } label: { Label("Parar el tramo", systemImage: "stop.circle") } }
                    Button { grabador.cambieDeTanque() } label: { Label("Cambié de tanque", systemImage: "fuelpump") }
                    if grabador.tanqueDesde != nil { Button(role: .destructive) { grabador.olvidarTanque() } label: { Label("Olvidar el tanque", systemImage: "xmark.circle") } }
                } header: { Rotulo("Cronómetros") } footer: { Text("Se ven en los casilleros de abajo: tocá uno y elegí TRAMO o TANQUE.") }
                    .listRowBackground(Color.clear)
                if grabador.compartido != nil {
                    Section { Button(role: .destructive) { grabador.dejarDeCompartir(); cerrar() } label: { Label("Dejar de compartir", systemImage: "dot.radiowaves.left.and.right") } }
                        .listRowBackground(Color.clear)
                }
                Section {} footer: {
                    Text("Es ayuda VFR con el GPS del teléfono: no es una autorización ni reemplaza la carta. La altura es la del GPS, no la del altímetro.")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Tema.noche)
            .navigationTitle("En vuelo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } }
        }
    }
}

/// El vuelo que quedó grabado: cuánto fue, registrarlo, bajarlo o seguir.
struct VueloGrabadoView: View {
    @EnvironmentObject var grabador: Grabador
    @Environment(\.dismiss) private var cerrar
    @State private var confirmarBorrar = false
    @State private var registrar = false

    var body: some View {
        if let track = grabador.track { contenido(track) } else { Color.clear.onAppear { cerrar() } }
    }

    private func contenido(_ track: TrackVuelo) -> some View {
        let r = Track.resumen(track.puntos)
        let m = Track.movimientos(track.puntos)
        return List {
            Section {
                Map(initialPosition: .automatic, interactionModes: []) {
                    MapPolyline(coordinates: track.puntos.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                        .stroke(Tema.cian, lineWidth: 4)
                }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                .frame(height: 220)
                .listRowInsets(EdgeInsets())
            }

            Section {
                LabeledContent("Ruta", value: track.ruta.isEmpty ? "—" : track.ruta)
                LabeledContent("Fecha", value: Track.fechaArgentina(track.inicio))
                LabeledContent("Tiempo grabado", value: "\(Int(r.minutos.rounded())) min")
                LabeledContent("Distancia", value: "\(Formato.horas(r.distanciaNm)) NM")
                if let a = r.altitudMaxFt { LabeledContent("Altitud máxima (GPS)", value: "\(Formato.entero(Int(a.rounded()))) ft") }
                LabeledContent("Despegues", value: "\(m.despegues.count)")
                LabeledContent("Aterrizajes", value: "\(m.aterrizajes.count)")
            } header: {
                Text("Lo que grabó el GPS")
            } footer: {
                Text("Los horarios del libro van con los del avión, no con estos.")
            }
            .listRowBackground(Color.clear)

            Section {
                Button { registrar = true } label: { Label("Registrar el vuelo", systemImage: "square.and.pencil") }
                if let gpx = grabador.archivoGpx() {
                    ShareLink(item: gpx) { Label("Compartir el GPX", systemImage: "square.and.arrow.up") }
                }
                Button { grabador.empezar(ruta: track.ruta, avionId: track.avionId, resuelta: RutaActiva.shared.ruta.vacia ? nil : RutaActiva.shared.resuelta) } label: {
                    Label("Seguir grabando", systemImage: "record.circle")
                }
                .disabled(!Track.sigue(track, ahora: Grabador.ahoraMs))
            }
            .listRowBackground(Color.clear)

            Section {
                Button("Borrar el vuelo grabado", role: .destructive) { confirmarBorrar = true }
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Vuelo grabado")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } }
        .sheet(isPresented: $registrar) {
            NavigationStack { RegistrarVueloView(modo: .nuevo(grabador.prellenado())) }
        }
        .confirmationDialog("¿Borrar el vuelo grabado?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { grabador.descartar() }
        } message: {
            Text("Se borra del teléfono. Si no lo bajaste ni lo registraste, se pierde.")
        }
    }
}
