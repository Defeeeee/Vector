import Charts
import MapKit
import SwiftUI

/// El Resumen de la web (`/dashboard/summary`) con todo ya calculado por `/api/app/resumen`
/// (`lib/resumen-app.ts`): los cinco períodos vienen de una vez, así cambiar de período no pide nada.
/// Arriba, la entrada a Tu año en vuelo.
struct ResumenView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(\.horizontalSizeClass) private var ancho
    @State private var resumen: Resumen?
    @State private var error: String?
    @State private var clave = "1a"
    @State private var tuAno = false

    var body: some View {
        ScrollView {
            if let resumen {
                contenido(resumen)
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos leer tu resumen", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Reintentar") { Task { await cargar() } }.buttonStyle(.borderedProminent)
                }
                .padding(.top, 80)
            } else {
                ProgressView().controlSize(.large).padding(.top, 120)
            }
        }
        .background(Tema.noche)
        .navigationTitle("Resumen")
        .refreshable { await cargar() }
        .task { if resumen == nil { await cargar() } }
        .onChange(of: sesion.cambiosEnLibro) { Task { await cargar() } }
        .fullScreenCover(isPresented: $tuAno) {
            if let t = resumen?.tuAno { TuAnoView(inicial: t) }
        }
    }

    private func cargar() async {
        do {
            let nuevo = try await sesion.resumen()
            withAnimation(.snappy) { resumen = nuevo }
            error = nil
        } catch {
            if resumen == nil { self.error = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func contenido(_ r: Resumen) -> some View {
        let p = r.periodos.first { $0.clave == clave } ?? r.periodos.last!
        let columnas = ancho == .regular ? [GridItem(.flexible(), spacing: 24, alignment: .top), GridItem(.flexible(), spacing: 24, alignment: .top)] : [GridItem(.flexible())]
        VStack(alignment: .leading, spacing: 16) {
            if let t = r.tuAno, t.datos.vuelos > 0 { EntradaTuAno(t: t.datos) { tuAno = true } }

            Picker("Período", selection: $clave.animation(.snappy)) {
                ForEach(r.periodos) { Text($0.etiqueta).tag($0.clave) }
            }
            .pickerStyle(.segmented)

            Cabecera(p: p)

            LazyVGrid(columns: columnas, alignment: .leading, spacing: 0) {
                EsteMesTarjeta(m: r.esteMes, racha: r.racha)
                MesesTarjeta(meses: r.porMes)
                if r.acumuladas.count > 1 { AcumuladasTarjeta(puntos: r.acumuladas) }
                CalorTarjeta(h: r.heatmap)
                if p.stats.flights > 0 {
                    MatrizTarjeta(m: p.matriz)
                    DistanciaTarjeta(m: p.millas)
                    if !p.aerodromos.isEmpty { AerodromosTarjeta(lista: p.aerodromos, total: p.totalAerodromos) }
                    if !p.rutas.isEmpty { RutasTarjeta(rutas: p.rutas, total: p.totalRutas) }
                    HorarioTarjeta(h: p.horario)
                    if !p.aviones.isEmpty { AvionesTarjeta(aviones: p.aviones) }
                    if !p.ideas.isEmpty { IdeasTarjeta(ideas: p.ideas) }
                }
            }
            if p.stats.flights == 0 {
                Text("No volaste en este período.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 32)
    }
}

// MARK: - Piezas

private struct Cabecera: View {
    let p: Resumen.Periodo
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Formato.horas(p.stats.totalHours)).font(Tema.numero(56)).minimumScaleFactor(0.5).lineLimit(1)
                    .contentTransition(.numericText())
                Text("h").font(.title2.weight(.semibold)).foregroundStyle(.secondary)
            }
            if p.aperturaHoras > 0 {
                Text("Incluye \(Formato.horas(p.aperturaHoras)) h de tu libro de papel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    dato("Vuelos", Formato.entero(p.stats.flights))
                    dato("Aterrizajes", Formato.entero(p.stats.landings))
                    dato("PIC", Formato.horas(p.stats.pic))
                }
                GridRow {
                    dato("Noche", Formato.horas(p.stats.night))
                    dato("Capota", Formato.horas(p.stats.hood))
                    dato("IMC", Formato.horas(p.stats.imc))
                }
            }
        }
        .padding(.top, 8)
    }
    private func dato(_ rotulo: String, _ valor: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(valor).font(Tema.numero(18, .semibold)).contentTransition(.numericText())
            Text(rotulo).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct EntradaTuAno: View {
    let t: TuAno
    let abrir: () -> Void
    var body: some View {
        Button(action: abrir) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TU \(String(t.anio)) EN VUELO").font(Tema.mono(11, .semibold)).foregroundStyle(Tema.cian).kerning(1.5)
                    Text("\(Formato.horas(t.horas)) h, \(Formato.entero(t.vuelos)) vuelos")
                        .font(Tema.display(22)).foregroundStyle(.white)
                    Text("Miralo en historias y compartilo").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Image(systemName: "play.circle.fill").font(.system(size: 38)).foregroundStyle(Tema.cian)
            }
            .padding(18)
            .background {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.05, green: 0.10, blue: 0.16), Color(red: 0.09, green: 0.06, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [Tema.cian.opacity(0.35), .clear], center: .topTrailing, startRadius: 0, endRadius: 220)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Abrir tu \(String(t.anio)) en vuelo")
    }
}

private struct EsteMesTarjeta: View {
    let m: Resumen.EsteMes
    let racha: Resumen.Racha
    var body: some View {
        Tarjeta(titulo: "Este mes") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Formato.horas(m.horas)).font(Tema.numero(34))
                Text("h").foregroundStyle(.secondary)
            }
            if m.meses > 0 {
                let arriba = m.diferencia >= 0
                Label("\(Formato.horas(abs(m.diferencia))) h \(arriba ? "arriba" : "abajo") de tu promedio de \(Formato.horas(m.promedio)) h", systemImage: arriba ? "arrow.up.right" : "arrow.down.right")
                    .font(.subheadline).foregroundStyle(arriba ? Tema.ok : .secondary)
            }
            if racha.semanas > 1 {
                Label("\(racha.semanas) semanas seguidas volando", systemImage: "flame.fill")
                    .font(.subheadline).foregroundStyle(Tema.aviso)
            }
        }
    }
}

private struct MesesTarjeta: View {
    let meses: [Resumen.Mes]
    var body: some View {
        Tarjeta(titulo: "Horas por mes") {
            Chart(Array(meses.enumerated()), id: \.offset) { i, m in
                BarMark(x: .value("Mes", "\(i)"), y: .value("Horas", m.hours))
                    .foregroundStyle(i == meses.count - 1 ? Tema.cian : Tema.cian.opacity(0.45))
                    .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: meses.indices.map { "\($0)" }) { v in
                    AxisValueLabel {
                        if let s = v.as(String.self), let i = Int(s) { Text(meses[i].name).font(.caption2) }
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 160)
        }
    }
}

private struct AcumuladasTarjeta: View {
    let puntos: [Resumen.Acumulado]
    var body: some View {
        Tarjeta(titulo: "Horas acumuladas") {
            Chart(Array(puntos.enumerated()), id: \.offset) { i, p in
                AreaMark(x: .value("Mes", i), y: .value("Horas", p.total))
                    .foregroundStyle(LinearGradient(colors: [Tema.cian.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Mes", i), y: .value("Horas", p.total))
                    .foregroundStyle(Tema.cian)
                    .interpolationMethod(.monotone)
            }
            .chartXAxis {
                AxisMarks(values: etiquetas) { v in
                    AxisValueLabel { if let i = v.as(Int.self) { Text(puntos[i].date).font(.caption2) } }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 150)
        }
    }
    private var etiquetas: [Int] {
        let paso = max(1, puntos.count / 4)
        return Array(stride(from: 0, to: puntos.count, by: paso))
    }
}

/// El mapa de calor del último año: una columna por semana, de lunes a domingo.
private struct CalorTarjeta: View {
    let h: Resumen.Heatmap
    var body: some View {
        Tarjeta(titulo: "Tu último año") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 3) {
                    ForEach(Array(h.weeks.enumerated()), id: \.offset) { _, semana in
                        VStack(spacing: 3) {
                            ForEach(0..<7, id: \.self) { d in
                                let dia = d < semana.count ? semana[d] : nil
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(color(dia))
                                    .frame(width: 11, height: 11)
                            }
                        }
                    }
                }
            }
            .defaultScrollAnchor(.trailing)
            Text("\(Formato.entero(h.totalDays)) días con vuelo · \(Formato.horas(h.totalHours)) h")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func color(_ d: Resumen.Dia?) -> Color {
        guard let d else { return .clear }
        guard d.hours > 0, h.max > 0 else { return Color.white.opacity(0.06) }
        return Tema.cian.opacity(0.25 + 0.75 * min(1, d.hours / h.max))
    }
}

/// El desglose como en el libro: filas por tipo de vuelo, columnas por función y día/noche.
private struct MatrizTarjeta: View {
    let m: Resumen.Matriz
    var body: some View {
        Tarjeta(titulo: "Desglose") {
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        ForEach(m.columns, id: \.self) { Text($0).font(Tema.mono(10)).foregroundStyle(.secondary) }
                        Text("Total").font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(m.rows.filter { $0.total > 0 }, id: \.self) { f in
                        GridRow {
                            Text(f.label).font(.subheadline)
                            ForEach(Array(f.cells.enumerated()), id: \.offset) { _, c in
                                Text(c > 0 ? Formato.horas(c) : "–").font(Tema.numero(14, .medium)).foregroundStyle(c > 0 ? .primary : .tertiary)
                            }
                            Text(Formato.horas(f.total)).font(Tema.numero(14, .semibold))
                        }
                    }
                }
            }
            if !m.extras.isEmpty {
                HStack(spacing: 16) {
                    ForEach(m.extras.filter { $0.value > 0 }, id: \.self) { e in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Formato.horas(e.value)).font(Tema.numero(15, .semibold))
                            Text(e.label).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

private struct DistanciaTarjeta: View {
    let m: Resumen.Millas
    var body: some View {
        Tarjeta(titulo: "Distancia") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Formato.entero(Int(m.totalNm.rounded()))).font(Tema.numero(34))
                Text("NM").font(Tema.mono(13)).foregroundStyle(.secondary)
            }
            let vueltas = m.totalNm / 21_639
            Text(vueltas >= 1 ? "\(Formato.horas(vueltas)) vueltas al mundo" : "\(Formato.entero(Int((vueltas * 100).rounded())))% de una vuelta al mundo")
                .font(.subheadline).foregroundStyle(.secondary)
            if m.masLargo > 0 {
                Text("El tramo más largo: \(Formato.entero(Int(m.masLargo.rounded()))) NM").font(.subheadline)
            }
            if m.estimadasNm > 0 || m.sinPosicion > 0 {
                Text(notas).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var notas: String {
        var partes: [String] = []
        if m.estimadasNm > 0 { partes.append("\(Formato.entero(Int(m.estimadasNm.rounded()))) NM estimadas en vuelos locales") }
        if m.sinPosicion > 0 { partes.append("\(m.sinPosicion) \(m.sinPosicion == 1 ? "vuelo" : "vuelos") con un aeródromo sin ubicar, sin contar") }
        return partes.joined(separator: " · ")
    }
}

private struct AerodromosTarjeta: View {
    let lista: [Resumen.Aerodromo]
    let total: Int
    var body: some View {
        Tarjeta(titulo: "Aeródromos") {
            let ubicados = lista.filter { $0.lat != nil && $0.lon != nil }
            if !ubicados.isEmpty {
                Map(interactionModes: [.pan, .zoom]) {
                    ForEach(ubicados) { a in
                        Annotation(a.icao, coordinate: CLLocationCoordinate2D(latitude: a.lat!, longitude: a.lon!)) {
                            Circle().fill(Tema.cian).frame(width: 8 + min(14, CGFloat(a.visits)), height: 8 + min(14, CGFloat(a.visits)))
                                .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1))
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                .environment(\.colorScheme, .dark)
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            ForEach(lista.prefix(6)) { a in
                HStack {
                    Text(a.icao).font(Tema.mono(14, .semibold)).frame(width: 52, alignment: .leading)
                    Text(a.nombre ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Text("\(a.visits)").font(Tema.numero(15, .semibold))
                }
            }
            if total > 6 { Text("y \(total - 6) más").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct RutasTarjeta: View {
    let rutas: [Resumen.Ruta]
    let total: Int
    var body: some View {
        Tarjeta(titulo: "Rutas que más volás") {
            ForEach(rutas.prefix(5), id: \.self) { r in
                HStack {
                    Text(r.origin == r.destination ? "\(r.origin) local" : "\(r.origin) → \(r.destination)")
                        .font(Tema.mono(14, .semibold))
                    Spacer()
                    Text("\(r.times)×").font(Tema.numero(14)).foregroundStyle(.secondary)
                    Text("\(Formato.horas(r.hours)) h").font(Tema.numero(14, .semibold)).frame(minWidth: 60, alignment: .trailing)
                }
            }
            if total > 5 { Text("y \(total - 5) más").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct HorarioTarjeta: View {
    let h: Resumen.Horario
    var body: some View {
        Tarjeta(titulo: "A qué hora volás") {
            Chart(Array(h.byHour.enumerated()), id: \.offset) { hora, horas in
                BarMark(x: .value("Hora", hora), y: .value("Horas", horas))
                    .foregroundStyle(hora == h.peakHour ? Tema.cian : Tema.cian.opacity(0.4))
            }
            .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 23]) { v in AxisValueLabel { if let i = v.as(Int.self) { Text("\(i) h").font(.caption2) } } } }
            .chartYAxis(.hidden)
            .frame(height: 110)
            HStack {
                ForEach(h.bands, id: \.self) { b in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Formato.horas(b.hours)).font(Tema.numero(15, .semibold))
                        Text(b.label).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct AvionesTarjeta: View {
    let aviones: [Resumen.AvionFila]
    var body: some View {
        Tarjeta(titulo: "Aviones") {
            let tope = aviones.map(\.total).max() ?? 1
            ForEach(aviones.prefix(6), id: \.self) { a in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(a.registration).font(Tema.mono(14, .semibold))
                        Text(a.type).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Text("\(Formato.horas(a.total)) h").font(Tema.numero(14, .semibold))
                    }
                    GeometryReader { g in
                        Capsule().fill(Color.white.opacity(0.06))
                            .overlay(alignment: .leading) { Capsule().fill(Tema.cian).frame(width: g.size.width * a.total / max(tope, 0.1)) }
                    }
                    .frame(height: 4)
                }
            }
        }
    }
}

private struct IdeasTarjeta: View {
    let ideas: [Resumen.Idea]
    var body: some View {
        Tarjeta(titulo: "Para pensar") {
            ForEach(ideas, id: \.self) { i in
                VStack(alignment: .leading, spacing: 3) {
                    Text(i.eyebrow.uppercased()).font(Tema.mono(10, .semibold)).foregroundStyle(Tema.cian).kerning(1)
                    Text(i.headline).font(.headline)
                    Text(i.detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)
            }
        }
    }
}
