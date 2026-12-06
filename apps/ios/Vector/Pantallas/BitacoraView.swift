import SwiftUI

/// El libro, de lo más nuevo a lo más viejo, por mes, de a 50 (`/flights/history`).
struct BitacoraView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var vuelos: [Vuelo] = []
    @State private var total = 0
    @State private var aviones: [String: Avion] = [:]
    @State private var buscar = ""
    @State private var cargando = false
    @State private var error: String?
    @State private var registrar = false

    private var meses: [(String, [Vuelo])] {
        var orden: [String] = []
        var grupos: [String: [Vuelo]] = [:]
        for v in vuelos {
            if grupos[v.mesClave] == nil { orden.append(v.mesClave) }
            grupos[v.mesClave, default: []].append(v)
        }
        return orden.map { ($0, grupos[$0] ?? []) }
    }

    var body: some View {
        List {
            ForEach(meses, id: \.0) { mes, lista in
                Section {
                    ForEach(lista) { v in
                        NavigationLink(value: v) {
                            FilaDeVuelo(tipo: tipo(v), ruta: v.rutaTexto, detalle: [v.fechaCorta, avion(v)?.registration ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), horas: Formato.horas(v.duration))
                        }
                        .listRowBackground(Tema.tarjeta)
                        .onAppear { if v.id == vuelos.last?.id { Task { await cargar(desdeCero: false) } } }
                    }
                } header: {
                    HStack {
                        Text(Vuelo.mesTexto(mes))
                        Spacer()
                        Text("\(Formato.horas(lista.reduce(0) { $0 + $1.duration })) h").monospacedDigit()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(nil)
                }
            }
            if cargando && !vuelos.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .overlay {
            if vuelos.isEmpty {
                if let error {
                    ContentUnavailableView {
                        Label("No pudimos leer el libro", systemImage: "wifi.exclamationmark")
                    } description: { Text(error) } actions: {
                        Button("Reintentar") { Task { await cargar(desdeCero: true) } }.buttonStyle(.borderedProminent)
                    }
                } else if cargando {
                    ProgressView().controlSize(.large)
                } else if !buscar.isEmpty {
                    ContentUnavailableView.search(text: buscar)
                } else {
                    ContentUnavailableView("Todavía no hay vuelos", systemImage: "airplane", description: Text("Los vuelos que cargues en Vector aparecen acá."))
                }
            }
        }
        .navigationTitle("Bitácora")
        .subtitulo(total > 0 ? "\(Formato.entero(total)) vuelos" : "")
        .navigationDestination(for: Vuelo.self) { v in VueloView(vuelo: v, avion: avion(v)) }
        .searchable(text: $buscar, prompt: "Ruta u observaciones")
        .onSubmit(of: .search) { Task { await cargar(desdeCero: true) } }
        .onChange(of: buscar) { _, nuevo in if nuevo.isEmpty { Task { await cargar(desdeCero: true) } } }
        .refreshable { await cargar(desdeCero: true) }
        .task {
            if vuelos.isEmpty { await cargar(desdeCero: true) }
            if aviones.isEmpty, let a = try? await sesion.aviones() { aviones = Dictionary(a.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x }) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { registrar = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Registrar vuelo")
            }
        }
        .sheet(isPresented: $registrar) {
            NavigationStack { RegistrarVueloView(modo: .nuevo(nil)) }
        }
        .onChange(of: sesion.cambiosEnLibro) { Task { await cargar(desdeCero: true) } }
    }

    private func avion(_ v: Vuelo) -> Avion? { v.aircraft_id.flatMap { aviones[$0] } }
    private func tipo(_ v: Vuelo) -> String {
        if avion(v)?.is_simulator == true { return "SIM" }
        return v.esLocal ? "LOC" : "TRV"
    }

    private func cargar(desdeCero: Bool) async {
        if cargando { return }
        if !desdeCero && vuelos.count >= total { return }
        cargando = true
        defer { cargando = false }
        do {
            let p = try await sesion.vuelos(offset: desdeCero ? 0 : vuelos.count, buscar: buscar)
            vuelos = desdeCero ? p.items : vuelos + p.items
            total = p.total
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Un vuelo, con el desglose como en el libro.
struct VueloView: View {
    let vuelo: Vuelo
    let avion: Avion?
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var volver
    @State private var corregir = false

    private var desglose: [(String, Double)] {
        [
            ("Piloto · día · local", vuelo.pic_day_loc), ("Piloto · día · travesía", vuelo.pic_day_tra),
            ("Piloto · noche · local", vuelo.pic_night_loc), ("Piloto · noche · travesía", vuelo.pic_night_tra),
            ("Copiloto · día · local", vuelo.sic_day_loc), ("Copiloto · día · travesía", vuelo.sic_day_tra),
            ("Copiloto · noche · local", vuelo.sic_night_loc), ("Copiloto · noche · travesía", vuelo.sic_night_tra),
            ("Instrumentos (IMC)", vuelo.imc_pil), ("Capota", vuelo.capota),
        ].compactMap { r in guard let v = r.1, v > 0 else { return nil }; return (r.0, v) }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        IconoVuelo(tipo: avion?.is_simulator == true ? "SIM" : vuelo.esLocal ? "LOC" : "TRV")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vuelo.rutaTexto).font(.title2.weight(.bold))
                            Text(vuelo.fechaTexto).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 0) {
                        cifra("Total", Formato.horas(vuelo.duration), "h")
                        Divider().frame(height: 36).overlay(Tema.borde)
                        cifra("Despegue", Vuelo.horaUtc(vuelo.takeoff), "UTC")
                        Divider().frame(height: 36).overlay(Tema.borde)
                        cifra("Aterrizaje", Vuelo.horaUtc(vuelo.landing), "UTC")
                    }
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Tema.tarjeta)

            Section("Vuelo") {
                if let a = avion {
                    LabeledContent("Aeronave", value: [a.registration, a.type ?? a.icao ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                }
                LabeledContent("Aterrizajes") { Text("\(vuelo.landings)").monospacedDigit() }
                if let p = vuelo.purpose { LabeledContent("Finalidad", value: p) }
                if let c = vuelo.cad_estado { LabeledContent("CAD de ANAC", value: c.capitalized) }
            }
            .listRowBackground(Tema.tarjeta)

            if !desglose.isEmpty {
                Section("Desglose") {
                    ForEach(desglose, id: \.0) { fila in
                        LabeledContent(fila.0) { Text("\(Formato.horas(fila.1)) h").monospacedDigit() }
                    }
                }
                .listRowBackground(Tema.tarjeta)
            }
            if let r = vuelo.remarks, !r.isEmpty {
                Section("Observaciones") { Text(r) }.listRowBackground(Tema.tarjeta)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle(vuelo.rutaTexto)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Corregir") { corregir = true } }
        }
        .sheet(isPresented: $corregir) {
            NavigationStack { RegistrarVueloView(modo: .corregir(vuelo)) }
        }
        // Lo que muestra ya no es lo guardado: se vuelve a la lista, que lo pide de nuevo.
        .onChange(of: sesion.cambiosEnLibro) { volver() }
    }

    private func cifra(_ r: String, _ v: String, _ unidad: String) -> some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v).font(Tema.numero(20))
                Text(unidad).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(r).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

extension View {
    /// El subtítulo debajo del título grande (iOS 26); antes, nada.
    @ViewBuilder
    func subtitulo(_ texto: String) -> some View {
        if #available(iOS 26.0, *) { navigationSubtitle(texto) } else { self }
    }
}
