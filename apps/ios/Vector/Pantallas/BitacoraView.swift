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
            if let error, vuelos.isEmpty {
                Falla(texto: error) { await cargar(desdeCero: true) }.listRowBackground(Tema.noche)
            }
            ForEach(meses, id: \.0) { mes, lista in
                Section {
                    ForEach(lista) { v in
                        NavigationLink(value: v) { FilaVuelo(vuelo: v, avion: v.aircraft_id.flatMap { aviones[$0] }) }
                            .listRowBackground(Tema.noche)
                            .onAppear { if v.id == vuelos.last?.id { Task { await cargar(desdeCero: false) } } }
                    }
                } header: {
                    HStack {
                        Text(Vuelo.mesTexto(mes).uppercased()).font(Tema.mono(11, fuerte: true)).tracking(1.4)
                        Spacer()
                        Text("\(Formato.horas(lista.reduce(0) { $0 + $1.duration })) h").font(Tema.mono(11))
                    }
                    .foregroundStyle(Tema.apagado)
                }
            }
            if cargando { ProgressView().frame(maxWidth: .infinity).listRowBackground(Tema.noche) }
            if !cargando && vuelos.isEmpty && error == nil {
                Text(buscar.isEmpty ? "Todavía no cargaste vuelos." : "Ningún vuelo con \"\(buscar)\".")
                    .font(Tema.display(15, .regular)).foregroundStyle(Tema.tenue).listRowBackground(Tema.noche)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tema.noche)
        .navigationTitle("Bitácora")
        .navigationDestination(for: Vuelo.self) { v in VueloView(vuelo: v, avion: v.aircraft_id.flatMap { aviones[$0] }) }
        .searchable(text: $buscar, prompt: "Ruta u observaciones")
        .onSubmit(of: .search) { Task { await cargar(desdeCero: true) } }
        .onChange(of: buscar) { _, nuevo in if nuevo.isEmpty { Task { await cargar(desdeCero: true) } } }
        .refreshable { await cargar(desdeCero: true) }
        .task {
            if vuelos.isEmpty { await cargar(desdeCero: true) }
            if aviones.isEmpty, let a = try? await sesion.aviones() { aviones = Dictionary(uniqueKeysWithValues: a.map { ($0.id, $0) }) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if total > 0 { Text("\(Formato.entero(total)) renglones").font(Tema.mono(11)).foregroundStyle(Tema.apagado) }
            }
        }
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

struct FilaVuelo: View {
    let vuelo: Vuelo
    let avion: Avion?
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(vuelo.rutaTexto).font(Tema.display(16, .semibold)).foregroundStyle(Tema.texto)
                Text([vuelo.fechaTexto, avion?.registration ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Tema.mono(11)).foregroundStyle(Tema.apagado)
            }
            Spacer()
            Text(Formato.horas(vuelo.duration)).font(Tema.mono(16, fuerte: true)).foregroundStyle(Tema.texto)
        }
        .padding(.vertical, 4)
    }
}

/// Un vuelo, con el desglose como en el libro.
struct VueloView: View {
    let vuelo: Vuelo
    let avion: Avion?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    Rotulo(texto: vuelo.fechaTexto, punto: true)
                    Text(vuelo.rutaTexto).font(Tema.display(30)).foregroundStyle(Tema.texto)
                    if let a = avion {
                        Text([a.registration, a.type ?? a.icao ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(Tema.mono(13)).foregroundStyle(Tema.tenue)
                    }
                }
                Bloque(titulo: "Tiempo") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 18) {
                        dato("Total", "\(Formato.horas(vuelo.duration)) h")
                        dato("Despegue", "\(Vuelo.horaUtc(vuelo.takeoff)) UTC")
                        dato("Aterrizaje", "\(Vuelo.horaUtc(vuelo.landing)) UTC")
                        dato("Aterrizajes", "\(vuelo.landings)")
                        if let p = vuelo.purpose { dato("Finalidad", p) }
                    }
                }
                let desglose = [
                    ("Piloto · día · local", vuelo.pic_day_loc), ("Piloto · día · travesía", vuelo.pic_day_tra),
                    ("Piloto · noche · local", vuelo.pic_night_loc), ("Piloto · noche · travesía", vuelo.pic_night_tra),
                    ("Copiloto · día · local", vuelo.sic_day_loc), ("Copiloto · día · travesía", vuelo.sic_day_tra),
                    ("Copiloto · noche · local", vuelo.sic_night_loc), ("Copiloto · noche · travesía", vuelo.sic_night_tra),
                    ("Instrumentos (IMC)", vuelo.imc_pil), ("Capota", vuelo.capota),
                ].compactMap { r -> (String, Double)? in guard let v = r.1, v > 0 else { return nil }; return (r.0, v) }
                if !desglose.isEmpty {
                    Bloque(titulo: "Desglose") {
                        VStack(spacing: 0) {
                            ForEach(desglose, id: \.0) { fila in
                                HStack {
                                    Text(fila.0).font(Tema.display(15, .medium)).foregroundStyle(Tema.tenue)
                                    Spacer()
                                    Text(Formato.horas(fila.1)).font(Tema.mono(14, fuerte: true)).foregroundStyle(Tema.texto)
                                }
                                .padding(.vertical, 10)
                                .overlay(alignment: .bottom) { Rectangle().fill(Tema.linea).frame(height: 1) }
                            }
                        }
                    }
                }
                if let r = vuelo.remarks, !r.isEmpty {
                    Bloque(titulo: "Observaciones") {
                        Text(r).font(Tema.display(15, .regular)).foregroundStyle(Tema.texto)
                    }
                }
                if let c = vuelo.cad_estado {
                    Bloque(titulo: "CAD de ANAC") {
                        Text(c.capitalized).font(Tema.display(15, .medium)).foregroundStyle(Tema.tenue)
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(Tema.noche)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func dato(_ r: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(r.uppercased()).font(Tema.mono(10)).tracking(1.2).foregroundStyle(Tema.apagado)
            Text(v).font(Tema.mono(17, fuerte: true)).foregroundStyle(Tema.texto)
        }
    }
}
