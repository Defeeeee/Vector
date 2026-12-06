import SwiftUI

/// Las tres preguntas del inicio de la web —¿puedo volar hoy?, ¿cuánto me falta?, ¿cuánto me
/// queda?— y los últimos vuelos. Todo viene calculado de `/api/app/inicio`.
struct InicioView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(\.horizontalSizeClass) private var ancho
    @State private var inicio: Inicio?
    @State private var error: String?
    @State private var registrar = false
    @State private var cuenta = false

    var body: some View {
        ScrollView {
            if let inicio {
                contenido(inicio)
            } else if let error {
                ContentUnavailableView {
                    Label("No pudimos leer tu bitácora", systemImage: "wifi.exclamationmark")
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
        .navigationTitle(inicio.map { "Hola, \($0.nombre)" } ?? "Inicio")
        .refreshable { await cargar() }
        .task { if inicio == nil { await cargar() } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { cuenta = true } label: { Image(systemName: "person.crop.circle") }
                    .accessibilityLabel("Cuenta")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { registrar = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Registrar vuelo")
            }
        }
        .sheet(isPresented: $registrar) {
            NavigationStack { RegistrarVueloView(modo: .nuevo(nil)) }
        }
        // La cuenta sale de las pestañas (0.8): la quinta es la búsqueda de aeródromos.
        .sheet(isPresented: $cuenta) {
            NavigationStack {
                CuentaView().toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Listo") { cuenta = false } }
                }
            }
        }
        .onChange(of: sesion.cambiosEnLibro) { Task { await cargar() } }
    }

    private func cargar() async {
        do {
            let nuevo = try await sesion.inicio()
            withAnimation(.snappy) { inicio = nuevo }
            error = nil
        } catch {
            if inicio == nil { self.error = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func contenido(_ i: Inicio) -> some View {
        let columnas = ancho == .regular ? [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)] : [GridItem(.flexible())]
        VStack(alignment: .leading, spacing: 16) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "es_AR"))).capitalizandoPrimera)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            if let e = i.estado { EstadoTarjeta(estado: e) }
            LazyVGrid(columns: columnas, alignment: .leading, spacing: 16) {
                if let c = i.carrera { HorasTarjeta(c: c) }
                if let l = i.licencia { LicenciaTarjeta(l: l) }
                if let q = i.queda { QuedaTarjeta(q: q) }
                if !i.chequeo.isEmpty { ChequeoTarjeta(items: i.chequeo) }
            }
            if !i.fajas.isEmpty { UltimosTarjeta(fajas: i.fajas) }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 32)
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - ¿Puedo volar hoy?

private struct EstadoTarjeta: View {
    let estado: EstadoPiloto
    var body: some View {
        let color = Tema.color(estado.tono)
        let simbolo = estado.tono == .ok ? "checkmark.seal.fill" : estado.tono == .mal ? "exclamationmark.octagon.fill" : "questionmark.circle.fill"
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: simbolo).font(.title3).foregroundStyle(color)
                Text("¿Puedo volar hoy?").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("RAAC \(estado.seccion)")
                    .font(.caption2.weight(.medium).monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.white.opacity(0.06), in: Capsule())
            }
            Text(estado.puede)
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            if let p = estado.paraVolver {
                Text(p).font(.callout).foregroundStyle(.secondary)
            }
            if let d = estado.detalle {
                Label(d, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(colors: [color.opacity(0.22), color.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(color.opacity(0.35)))
    }
}

// MARK: - Horas

private struct HorasTarjeta: View {
    let c: Carrera
    var body: some View {
        Tarjeta(titulo: "Horas de vuelo", icono: "clock.fill") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Formato.horas(c.total)).font(Tema.numero(46)).minimumScaleFactor(0.6).lineLimit(1)
                Text("h").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    dato("airplane.departure", "Vuelos", Formato.entero(c.vuelos))
                    dato("arrow.down.to.line", "Aterrizajes", Formato.entero(c.aterrizajes))
                }
                GridRow {
                    dato("moon.stars.fill", "Noche", Formato.horas(c.noche))
                    dato("calendar", "Últimos 30 días", Formato.horas(c.ultimos30))
                }
            }
        }
    }
    private func dato(_ icono: String, _ rotulo: String, _ valor: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icono).font(.footnote.weight(.semibold)).foregroundStyle(Tema.cian).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(valor).font(Tema.numero(17, .semibold))
                Text(rotulo).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Camino a la licencia

private struct LicenciaTarjeta: View {
    let l: Licencia
    private var total: Requisito? { l.requisitos.first { $0.clave == "total" } ?? l.requisitos.first }

    var body: some View {
        Tarjeta(titulo: "Camino a la \(l.meta)", icono: "graduationcap.fill") {
            HStack(spacing: 18) {
                if let t = total {
                    Gauge(value: min(t.actual, t.objetivo), in: 0...max(t.objetivo, 1)) {
                        EmptyView()
                    } currentValueLabel: {
                        Text("\(Int((min(1, t.actual / max(t.objetivo, 1))) * 100))%").font(Tema.numero(15))
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(Tema.cian)
                    .scaleEffect(1.25)
                    .frame(width: 70, height: 70)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.faltan > 0 ? "Te faltan \(Formato.horas(l.faltan)) h" : "Tenés las horas")
                        .font(.title3.weight(.bold))
                    Text("RAAC \(l.seccion)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 10) {
                ForEach(l.requisitos) { r in
                    HStack(spacing: 10) {
                        Image(systemName: r.completo ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(r.completo ? Tema.ok : .secondary)
                        Text(r.label).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text(r.completo ? (r.esHoras ? "\(Formato.horas(r.actual)) h" : Formato.entero(Int(r.actual))) : "\(numero(r, r.actual)) de \(numero(r, r.objetivo))")
                            .font(Tema.numero(14, .medium))
                            .foregroundStyle(r.completo ? .secondary : .primary)
                    }
                }
            }
        }
    }
    private func numero(_ r: Requisito, _ v: Double) -> String {
        r.esHoras ? Formato.horas(v, decimales: v == v.rounded() ? 0 : 1) : Formato.entero(Int(v))
    }
}

// MARK: - Pack o saldo

private struct QuedaTarjeta: View {
    let q: Queda
    var body: some View {
        if q.modo == "pack", let restan = q.restan {
            Tarjeta(titulo: "Tu pack", icono: "shippingbox.fill") {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Formato.horas(restan)).font(Tema.numero(40)).foregroundStyle(q.poco == true ? Tema.aviso : .primary)
                    Text("h restantes").font(.headline).foregroundStyle(.secondary)
                }
                if let total = q.total, total > 0 {
                    ProgressView(value: min(restan, total), total: total).tint(q.poco == true ? Tema.aviso : Tema.cian)
                    Text("de \(Formato.horas(total, decimales: 0)) h\(q.detalle.map { " · \($0)" } ?? "")").font(.footnote).foregroundStyle(.secondary)
                }
                if let a = q.alcanza { Label("Te alcanza hasta el \(a)", systemImage: "calendar.badge.clock").font(.footnote).foregroundStyle(.secondary) }
            }
        } else if let s = q.saldoTexto {
            Tarjeta(titulo: "Tu saldo", icono: "creditcard.fill") {
                Text(s).font(Tema.numero(40)).foregroundStyle((q.saldo ?? 0) < 0 ? Tema.mal : .primary)
                if let m = q.mes { Label("Este mes: \(m)", systemImage: "calendar").font(.footnote).foregroundStyle(.secondary) }
                if let h = q.alcanzaHoras { Label("Te alcanza para unas \(h) h", systemImage: "airplane").font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}

// MARK: - Lista de chequeo

private struct ChequeoTarjeta: View {
    let items: [ItemChequeo]
    var body: some View {
        Tarjeta(titulo: "Vencimientos", icono: "checklist") {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                    HStack(spacing: 10) {
                        Image(systemName: Tema.icono(i.tono)).foregroundStyle(Tema.color(i.tono))
                        Text(i.etiqueta).font(.subheadline)
                        Spacer()
                        Text(i.valor).font(Tema.numero(15, .semibold)).foregroundStyle(i.tono == .ok ? .secondary : Tema.color(i.tono))
                    }
                    .padding(.vertical, 10)
                    if n < items.count - 1 { Divider().overlay(Tema.borde) }
                }
            }
        }
    }
}

// MARK: - Últimos vuelos

private struct UltimosTarjeta: View {
    let fajas: [Faja]
    var body: some View {
        Tarjeta(titulo: "Últimos vuelos", icono: "book.closed.fill") {
            VStack(spacing: 0) {
                ForEach(Array(fajas.enumerated()), id: \.element.id) { n, f in
                    FilaDeVuelo(tipo: f.tipo, ruta: f.ruta, detalle: [f.fecha.capitalizandoPrimera, f.matricula].filter { !$0.isEmpty }.joined(separator: " · "), horas: f.horas)
                        .padding(.vertical, 9)
                    if n < fajas.count - 1 { Divider().overlay(Tema.borde).padding(.leading, 48) }
                }
            }
        }
    }
}

extension String {
    /// "domingo, 6 de diciembre" → "Domingo, 6 de diciembre" (`capitalized` haría "De Diciembre").
    var capitalizandoPrimera: String { prefix(1).uppercased() + dropFirst() }
}
