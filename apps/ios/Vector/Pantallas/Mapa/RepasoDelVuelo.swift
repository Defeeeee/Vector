import Charts
import MapKit
import SwiftUI

// El repaso del vuelo grabado (0.15): el recorrido con su altura y su velocidad, contra lo planificado.

/// El que se acaba de terminar.
struct VueloGrabadoView: View {
    @EnvironmentObject var grabador: Grabador
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        if let t = grabador.track {
            RepasoView(track: t, borrar: { grabador.descartar(); cerrar() }) {
                Button { grabador.empezar(ruta: t.ruta, avionId: t.avionId, resuelta: RutaActiva.shared.ruta.vacia ? nil : RutaActiva.shared.resuelta) } label: {
                    Label("Seguir grabando", systemImage: "record.circle")
                }
                .disabled(!Track.sigue(t, ahora: Grabador.ahoraMs))
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { NavigationLink("Anteriores") { VuelosGrabadosView() } }
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } }
            }
        } else { Color.clear.onAppear { cerrar() } }
    }
}

struct VuelosGrabadosView: View {
    @State private var vuelos: [TrackVuelo] = []

    var body: some View {
        List {
            ForEach(vuelos, id: \.inicio) { t in
                let r = Track.resumen(t.puntos)
                NavigationLink {
                    RepasoView(track: t, borrar: { VuelosGrabados.borrar(t); vuelos.removeAll { $0.inicio == t.inicio } }) { EmptyView() }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.ruta.isEmpty ? "Sin ruta" : t.ruta).font(Tema.mono(16, .semibold)).lineLimit(1)
                        Text("\(Repaso.dia(t.inicio)) · \(Ruta.duracionCorta(Repaso.enElAireMin(t.puntos) ?? r.minutos)) · \(Formato.entero(Int(r.distanciaNm.rounded()))) NM").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .listRowBackground(Color.clear)
            Text(vuelos.isEmpty ? "Todavía no hay vuelos. Cada uno que grabes desde el Mapa queda acá, en este equipo." : "Están sólo en este equipo: no se suben. Si borrás la app, se pierden.")
                .font(.footnote).foregroundStyle(.secondary)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Vuelos grabados")
        .navigationBarTitleDisplayMode(.inline)
        .task { vuelos = VuelosGrabados.todos() }
    }
}

struct RepasoView<Mas: View>: View {
    let track: TrackVuelo
    let borrar: () -> Void
    @ViewBuilder let mas: () -> Mas
    @Environment(\.dismiss) private var cerrar
    @State private var registrar = false
    @State private var confirmar = false
    /// El momento que se mira, en ms.
    @State private var t: Double?
    @State private var andando = false
    @State private var gpx: URL?

    private var ahora: PuntoTrack? {
        guard let t else { return nil }
        let p = track.puntos
        var a = 0, b = p.count - 1
        while a < b { let m = (a + b) / 2; if p[m].t < t { a = m + 1 } else { b = m } }
        return p.indices.contains(a) ? p[a] : nil
    }

    var body: some View {
        let r = Track.resumen(track.puntos), m = Track.movimientos(track.puntos)
        List {
            Section {
                VStack(spacing: 0) {
                    MapaDelRepaso(track: track, ahora: ahora).frame(height: 300)
                    momento.padding(.horizontal, 18).padding(.vertical, 10)
                    CurvasDelVuelo(track: track, t: $t).padding(.horizontal, 14)
                    reproductor.padding(.horizontal, 18).padding(.vertical, 6)
                }
                .listRowInsets(EdgeInsets())
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)

            if let p = track.plan { contraElPlan(p) }

            Section {
                LabeledContent("Fecha", value: Repaso.dia(track.inicio))
                if let a = Repaso.enElAireMin(track.puntos) { LabeledContent("En el aire", value: Ruta.duracionCorta(a)) }
                LabeledContent("Grabado", value: Ruta.duracionCorta(r.minutos))
                LabeledContent("Distancia", value: "\(Formato.horas(r.distanciaNm)) NM")
                if let a = r.altitudMaxFt { LabeledContent("Altitud máxima (GPS)", value: "\(Formato.entero(Int(a.rounded()))) ft") }
                LabeledContent("Despegues y aterrizajes", value: "\(m.despegues.count) y \(m.aterrizajes.count)")
            } header: { Rotulo("Lo que grabó el GPS") }
            .listRowBackground(Color.clear)

            Section {
                Button { registrar = true } label: { Label("Registrar el vuelo", systemImage: "square.and.pencil") }
                if let gpx { ShareLink(item: gpx) { Label("Compartir el GPX", systemImage: "square.and.arrow.up") } }
                mas()
                Button(role: .destructive) { confirmar = true } label: { Label("Borrar el vuelo grabado", systemImage: "trash") }
            } footer: {
                Text("Al registrarlo van la fecha, la ruta, el avión y los aterrizajes. Los horarios los ponés vos, con los del avión.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(track.ruta.isEmpty ? "Vuelo grabado" : track.ruta)
        .navigationBarTitleDisplayMode(.inline)
        .task { gpx = Grabador.archivoGpx(track); if t == nil { t = track.puntos.first?.t } }
        .task(id: andando) { await reproducir() }
        .sheet(isPresented: $registrar) { NavigationStack { RegistrarVueloView(modo: .nuevo(Grabador.prellenado(track))) } }
        .confirmationDialog("¿Borrar el vuelo grabado?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { borrar(); cerrar() }
        } message: { Text("Se borra del teléfono. Si no lo bajaste ni lo registraste, se pierde.") }
    }

    /// Los datos del momento elegido.
    private var momento: some View {
        let p = ahora
        return HStack(spacing: 0) {
            dato("HORA", p.map { Hora.argentina(Date(timeIntervalSince1970: $0.t / 1000)) } ?? "—", nil)
            dato("ALT GPS", p?.altFt.map { Formato.entero(Int(($0 / 10).rounded()) * 10) } ?? "—", "ft")
            dato("GS", p?.gsKt.map { "\(Int($0))" } ?? "—", "kt")
            dato("VARIO", p.flatMap(vario).map { "\($0 > 0 ? "+" : $0 < 0 ? "−" : "")\(abs($0))" } ?? "—", "fpm")
        }
    }

    private func vario(_ p: PuntoTrack) -> Int? {
        Navegar.vario(track.puntos.filter { $0.t <= p.t && p.t - $0.t < 60_000 }, Date(timeIntervalSince1970: p.t / 1000)).map { Int(($0 / 50).rounded()) * 50 }
    }

    private func dato(_ r: String, _ v: String, _ u: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(r).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v).font(Tema.numero(22)).lineLimit(1).minimumScaleFactor(0.6)
                if let u, v != "—" { Text(u).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var reproductor: some View {
        HStack(spacing: 14) {
            Button {
                if !andando, t == nil || t! >= (track.puntos.last?.t ?? 0) { t = track.puntos.first?.t }
                andando.toggle()
            } label: { Image(systemName: andando ? "pause.fill" : "play.fill").font(.title3).foregroundStyle(Tema.cian).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel(andando ? "Pausa" : "Reproducir el vuelo")
            if let a = track.puntos.first?.t, let b = track.puntos.last?.t, b > a {
                Slider(value: Binding(get: { t ?? a }, set: { andando = false; t = $0 }), in: a...b).tint(Tema.cian).accessibilityLabel("Momento del vuelo")
            }
        }
    }

    /// El vuelo entero en medio minuto, sea largo o corto.
    private func reproducir() async {
        guard andando, let a = track.puntos.first?.t, let b = track.puntos.last?.t, b > a else { return }
        while andando, !Task.isCancelled {
            let sigue = (t ?? a) + (b - a) / 300
            t = min(b, sigue)
            if sigue >= b { andando = false; return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    @ViewBuilder
    private func contraElPlan(_ p: PlanVolado) -> some View {
        let tramos = Repaso.tramos(track.puntos, p)
        Section {
            Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Text("TRAMO").gridColumnAlignment(.leading); Text("PLAN"); Text("REAL"); Text("DIF.")
                }
                .font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
                ForEach(Array(tramos.enumerated()), id: \.offset) { i, x in
                    fila(nombre(p.puntos[i]) + " → " + nombre(p.puntos[i + 1]), x.planMin, x.realMin, fuerte: false)
                }
                if tramos.count > 1 {
                    let plan = tramos.allSatisfy { $0.planMin != nil } ? tramos.reduce(0) { $0 + $1.planMin! } : nil
                    let real = tramos.allSatisfy { $0.realMin != nil } ? tramos.reduce(0) { $0 + $1.realMin! } : nil
                    fila("Total", plan, real, fuerte: true)
                }
            }
            .padding(.vertical, 4)
            LabeledContent("Altitud", value: "\(Formato.entero(Int(p.altitudFt))) ft planificada" + (Repaso.crucero(track.puntos).map { ", \(Formato.entero(Int(($0 / 50).rounded()) * 50)) volada" } ?? ""))
            if let d = Repaso.desvioMaximo(track.puntos, p.puntos.map(\.punto)) {
                Button { andando = false; t = d.t } label: {
                    LabeledContent("Lo más que te apartaste") { Text("\(Aviso.nmCorto(d.nm)) NM").foregroundStyle(Tema.cian) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Muestra dónde")
            }
        } header: { Rotulo("Planificado y real") } footer: {
            Text("Contra la ruta con la que saliste. «Real» va del despegue al aterrizaje, según la velocidad del GPS; un tramo sin tiempo es que no pasaste a menos de 3 NM de una de sus puntas. La altitud es la que más mantuviste." + (tramos.contains { $0.planMin == nil } ? " Sin TAS del avión no había tiempo planificado." : ""))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .listRowBackground(Color.clear)
    }

    private func nombre(_ p: PuntoRuta) -> String { Planilla.nombreCorto(p) }

    private func fila(_ n: String, _ plan: Double?, _ real: Double?, fuerte: Bool) -> some View {
        let dif = plan.flatMap { p in real.map { Int($0.rounded()) - Int(p.rounded()) } }
        return GridRow {
            Text(n).font(.subheadline.weight(fuerte ? .bold : .semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            Text(plan.map(ResumenDeRuta.reloj) ?? "—").font(Tema.numero(17)).foregroundStyle(.secondary)
            Text(real.map(ResumenDeRuta.reloj) ?? "—").font(Tema.numero(17))
            Text(dif.map { $0 == 0 ? "0" : "\($0 > 0 ? "+" : "−")\(abs($0))" } ?? "—").font(Tema.numero(17)).foregroundStyle((dif.map { abs($0) } ?? 0) >= 5 ? Tema.aviso : .secondary)
        }
    }
}

/// El recorrido, del cian (abajo) al amarillo (arriba), y lo planificado a rayas.
private struct MapaDelRepaso: View {
    let track: TrackVuelo
    let ahora: PuntoTrack?

    private struct Trozo: Identifiable { var id: Int; var puntos: [CLLocationCoordinate2D]; var color: Color }
    @State private var trozos: [Trozo] = []

    private static func trozos(_ track: TrackVuelo) -> [Trozo] {
        let p = Repaso.ralear(track.puntos, 300), alturas = p.compactMap(\.altFt)
        let abajo = alturas.min() ?? 0, rango = max(200, (alturas.max() ?? 0) - abajo)
        return stride(from: 0, to: max(0, p.count - 1), by: 3).map { i in
            let t = p[i...min(i + 3, p.count - 1)]
            let k = t.first?.altFt.map { ($0 - abajo) / rango }
            return Trozo(id: i, puntos: t.map { .init(latitude: $0.lat, longitude: $0.lon) },
                         color: k.map { Color(red: 0.13 + 0.87 * $0, green: 0.78 + 0.04 * $0, blue: 0.93 - 0.75 * $0) } ?? .white)
        }
    }

    var body: some View {
        Map(initialPosition: .automatic) {
            if let r = track.plan?.puntos, r.count > 1 {
                MapPolyline(coordinates: r.map { .init(latitude: $0.lat, longitude: $0.lon) }).stroke(Tema.magenta.opacity(0.9), style: .init(lineWidth: 2.5, dash: [6, 6]))
            }
            ForEach(trozos) { MapPolyline(coordinates: $0.puntos).stroke($0.color, style: .init(lineWidth: 4.5, lineCap: .round)) }
            if let a = ahora {
                Annotation("", coordinate: .init(latitude: a.lat, longitude: a.lon)) {
                    Circle().fill(.white).frame(width: 16, height: 16).overlay(Circle().stroke(Tema.noche, lineWidth: 3))
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Text("Más bajo"); LinearGradient(colors: [Color(red: 0.13, green: 0.78, blue: 0.93), Color(red: 1, green: 0.82, blue: 0.18)], startPoint: .leading, endPoint: .trailing).frame(width: 54, height: 5).clipShape(Capsule()); Text("más alto")
            }
            .font(Tema.mono(10, .semibold)).padding(.horizontal, 8).padding(.vertical, 5).background(Tema.noche.opacity(0.8)).padding(8)
        }
        .onAppear { if trozos.isEmpty { trozos = Self.trozos(track) } }
    }
}

/// Altura y velocidad, una abajo de la otra con la misma hora. Arrastrar el dedo elige el momento.
private struct CurvasDelVuelo: View {
    let track: TrackVuelo
    @Binding var t: Double?
    @State private var puntos: [PuntoTrack] = []

    private var elegida: Binding<Date?> {
        Binding(get: { nil }, set: { if let d = $0 { t = d.timeIntervalSince1970 * 1000 } })
    }

    var body: some View {
        VStack(spacing: 10) {
            if puntos.contains(where: { $0.altFt != nil }) { curva("ALTITUD, FT", \.altFt, Tema.cian, plan: track.plan?.altitudFt).frame(height: 120) }
            else { Text("El GPS no dio la altura en este vuelo.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
            curva("VELOCIDAD, KT", \.gsKt, .white, plan: nil).frame(height: 90)
        }
        .onAppear { if puntos.isEmpty { puntos = Repaso.ralear(track.puntos, 300) } }
    }

    private func curva(_ titulo: String, _ k: KeyPath<PuntoTrack, Double?>, _ color: Color, plan: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(titulo).foregroundStyle(.secondary)
                Spacer()
                if plan != nil { Text("- - planificada").foregroundStyle(Tema.magenta) }
            }
            .font(Tema.mono(10, .semibold))
            Chart {
                ForEach(puntos, id: \.t) { p in
                    if let v = p[keyPath: k] {
                        LineMark(x: .value("Hora", Date(timeIntervalSince1970: p.t / 1000)), y: .value(titulo, v)).foregroundStyle(color).lineStyle(.init(lineWidth: 2))
                    }
                }
                if let plan { RuleMark(y: .value("Plan", plan)).foregroundStyle(Tema.magenta).lineStyle(.init(lineWidth: 1.5, dash: [5, 5])) }
                if let t { RuleMark(x: .value("Ahora", Date(timeIntervalSince1970: t / 1000))).foregroundStyle(.white.opacity(0.7)).lineStyle(.init(lineWidth: 1)) }
            }
            .chartXSelection(value: elegida)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in AxisValueLabel { if let d = v.as(Date.self) { Text(Hora.argentina(d)).font(Tema.mono(10)) } } } }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine().foregroundStyle(.white.opacity(0.1))
                AxisValueLabel { Text(Formato.entero(Int(v.as(Double.self) ?? 0))).font(Tema.mono(10)) }
            } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Curva de \(titulo.lowercased())")
    }
}
