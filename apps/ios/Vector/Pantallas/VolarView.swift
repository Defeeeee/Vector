import MapKit
import SwiftUI

/// Volar: grabar el vuelo con el GPS, también con el teléfono bloqueado (plan 12, 0.3.0).
struct VolarView: View {
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        Group {
            if grabador.estado != .quieto {
                PantallaDeVuelo()
            } else if let track = grabador.track, track.terminado != nil {
                VueloGrabadoView(track: track)
            } else {
                PrepararVuelo()
            }
        }
        .animation(.snappy, value: grabador.estado)
    }
}

// MARK: - Antes de salir

private struct PrepararVuelo: View {
    @EnvironmentObject var grabador: Grabador
    @EnvironmentObject var sesion: Sesion
    @State private var ruta = ""
    @State private var aviones: [Avion] = []
    @State private var avionId: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "location.north.line.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Tema.cian)
                    Text("Grabá el vuelo con el GPS del teléfono.")
                        .font(.title3.weight(.semibold))
                    Text("Sigue grabando con la pantalla bloqueada. Al terminar te da el recorrido en GPX y los aterrizajes que vio, para registrarlo.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Tema.tarjeta)

            Section("El vuelo") {
                TextField("Ruta, por ejemplo SADF SADM", text: $ruta)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Picker("Avión", selection: $avionId) {
                    Text("Sin elegir").tag(String?.none)
                    ForEach(aviones.filter { $0.is_simulator != true }) { a in
                        Text([a.registration, a.type].compactMap { $0 }.joined(separator: " · ")).tag(Optional(a.id))
                    }
                }
            }
            .listRowBackground(Tema.tarjeta)

            Section {
                Button {
                    grabador.empezar(ruta: ruta.trimmingCharacters(in: .whitespaces), avionId: avionId)
                } label: {
                    Label("Empezar a grabar", systemImage: "record.circle")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Tema.cian)
                .foregroundStyle(Tema.noche)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text("Es ayuda VFR: lo que manda es lo que anotás del avión. El recorrido queda en tu teléfono.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Volar")
        .task {
            aviones = (try? await sesion.aviones()) ?? []
            if avionId == nil, aviones.filter({ $0.is_simulator != true }).count == 1 {
                avionId = aviones.first { $0.is_simulator != true }?.id
            }
        }
    }
}

// MARK: - En vuelo

private struct PantallaDeVuelo: View {
    @EnvironmentObject var grabador: Grabador
    @State private var camara: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var confirmar = false
    @State private var avisoCerrado = false

    private var coordenadas: [CLLocationCoordinate2D] {
        (grabador.track?.puntos ?? []).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    /// Aterrizó y está quieto hace un minuto: se ofrece terminar (como `movimientosDelTrack` en la web).
    private func aterrizo(_ ahora: Date) -> Bool {
        let m = grabador.movimientos
        guard let desde = m.enTierraDesde, m.quieto else { return false }
        return ahora.timeIntervalSince1970 * 1000 - desde > 60_000
    }

    var body: some View {
        ZStack {
            Map(position: $camara) {
                if coordenadas.count > 1 {
                    MapPolyline(coordinates: coordenadas)
                        .stroke(Tema.cian, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
                MapScaleView()
            }
            .ignoresSafeArea()

            VStack(spacing: 10) {
                Instrumentos()
                if grabador.estado == .sinPermiso {
                    Banda(icono: "location.slash.fill", texto: "Vector no tiene permiso de ubicación. Activalo en Ajustes → Vector → Ubicación.", color: Tema.mal)
                }
                TimelineView(.periodic(from: .now, by: 5)) { ctx in
                    if aterrizo(ctx.date) && !avisoCerrado {
                        HStack {
                            Banda(icono: "airplane.arrival", texto: "Aterrizaste. ¿Terminás el vuelo?", color: Tema.ok)
                            Button("Terminar") { grabador.terminar() }
                                .buttonStyle(.borderedProminent).tint(Tema.ok).foregroundStyle(Tema.noche)
                            Button { avisoCerrado = true } label: { Image(systemName: "xmark") }
                                .buttonStyle(.bordered)
                        }
                    } else if let en = grabador.ultimaEn, ctx.date.timeIntervalSince(en) > 30 {
                        Banda(icono: "antenna.radiowaves.left.and.right.slash", texto: "Sin GPS hace \(Int(ctx.date.timeIntervalSince(en))) s.", color: Tema.aviso)
                    }
                }
                Spacer()
                HStack(spacing: 12) {
                    Label("Sigue grabando con el teléfono bloqueado", systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(role: .destructive) { confirmar = true } label: {
                        Text("Terminar").font(.headline).padding(.horizontal, 8).frame(minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(Tema.mal)
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("¿Terminar el vuelo?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Terminar", role: .destructive) { grabador.terminar() }
        } message: {
            Text("Deja de grabar. El recorrido queda guardado para bajarlo o registrarlo.")
        }
    }
}

/// GS, derrota, altitud y el tiempo desde que empezó a grabar.
private struct Instrumentos: View {
    @EnvironmentObject var grabador: Grabador

    var body: some View {
        let l = grabador.ultima
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 0) {
                celda("GS", l?.gsKt.map { String(Int($0.rounded())) } ?? "—", "kt")
                celda("TRK", l?.rumbo.map { String(format: "%03d", Int($0.rounded()) % 360) } ?? "—", "°")
                celda("ALT", l?.altitudFt.map { Formato.entero(Int(($0 / 10).rounded()) * 10) } ?? "—", "ft")
                celda("TIEMPO", tiempo(ctx.date), nil)
            }
        }
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .topLeading) {
            Circle().fill(Tema.mal).frame(width: 8, height: 8).padding(10)
                .opacity(grabador.estado == .grabando ? 1 : 0)
        }
    }

    private func tiempo(_ ahora: Date) -> String {
        guard let inicio = grabador.track?.inicio else { return "—" }
        let s = max(0, Int(ahora.timeIntervalSince1970 - inicio / 1000))
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    private func celda(_ rotulo: String, _ valor: String, _ unidad: String?) -> some View {
        VStack(spacing: 2) {
            Text(rotulo).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(valor).font(Tema.numero(24)).lineLimit(1).minimumScaleFactor(0.6)
                if let unidad { Text(unidad).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct Banda: View {
    let icono: String
    let texto: String
    let color: Color

    var body: some View {
        Label(texto, systemImage: icono)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Después

private struct VueloGrabadoView: View {
    @EnvironmentObject var grabador: Grabador
    @Environment(\.openURL) private var abrir
    let track: TrackVuelo
    @State private var confirmarBorrar = false

    var body: some View {
        let r = Track.resumen(track.puntos)
        let m = Track.movimientos(track.puntos)
        List {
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
            .listRowBackground(Tema.tarjeta)

            Section {
                if let url = grabador.urlRegistrar() {
                    Button { abrir(url) } label: { Label("Registrar el vuelo", systemImage: "square.and.pencil") }
                }
                if let gpx = grabador.archivoGpx() {
                    ShareLink(item: gpx) { Label("Compartir el GPX", systemImage: "square.and.arrow.up") }
                }
                Button { grabador.empezar(ruta: track.ruta, avionId: track.avionId) } label: {
                    Label("Seguir grabando", systemImage: "record.circle")
                }
                .disabled(!Track.sigue(track, ahora: Grabador.ahoraMs))
            }
            .listRowBackground(Tema.tarjeta)

            Section {
                Button("Borrar el vuelo grabado", role: .destructive) { confirmarBorrar = true }
            }
            .listRowBackground(Tema.tarjeta)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Vuelo grabado")
        .confirmationDialog("¿Borrar el vuelo grabado?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { grabador.descartar() }
        } message: {
            Text("Se borra del teléfono. Si no lo bajaste ni lo registraste, se pierde.")
        }
    }
}
