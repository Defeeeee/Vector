import SwiftUI

/// Las tres preguntas del inicio de la web —¿puedo volar hoy?, ¿cuánto me falta?, ¿cuánto me
/// queda?— y los últimos vuelos. Todo viene calculado de `/api/app/inicio`.
struct InicioView: View {
    @EnvironmentObject var sesion: Sesion
    @State private var inicio: Inicio?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if let inicio {
                    encabezado(inicio)
                    if let e = inicio.estado { puedoVolar(e) }
                    if let c = inicio.carrera { horas(c) }
                    if let l = inicio.licencia { camino(l) }
                    if let q = inicio.queda { queda(q) }
                    if !inicio.chequeo.isEmpty { chequeo(inicio.chequeo) }
                    if !inicio.fajas.isEmpty { ultimos(inicio.fajas) }
                } else if let error {
                    Falla(texto: error) { await cargar() }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .background(Tema.noche)
        .refreshable { await cargar() }
        .task { if inicio == nil { await cargar() } }
        .navigationBarHidden(true)
    }

    private func cargar() async {
        do {
            inicio = try await sesion.inicio()
            error = nil
        } catch {
            if inicio == nil { self.error = error.localizedDescription }
        }
    }

    // MARK: - Bloques

    private func encabezado(_ i: Inicio) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Rotulo(texto: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "es_AR"))), punto: true)
            Text("Hola, \(i.nombre)")
                .font(Tema.display(34))
                .foregroundStyle(Tema.texto)
        }
        .padding(.top, 16)
    }

    private func puedoVolar(_ e: EstadoPiloto) -> some View {
        let color: Color = e.tono == .ok ? Tema.ok : e.tono == .mal ? Tema.mal : Tema.tenue
        return VStack(alignment: .leading, spacing: 10) {
            Rotulo(texto: "¿Puedo volar hoy?")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(e.puede)
                    .font(Tema.display(22))
                    .foregroundStyle(Tema.texto)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let p = e.paraVolver {
                Text(p).font(Tema.display(15, .regular)).foregroundStyle(Tema.tenue)
            }
            if let d = e.detalle {
                Text(d).font(Tema.display(13, .regular)).foregroundStyle(Tema.apagado)
            }
            Text("RAAC \(e.seccion)").font(Tema.mono(11)).foregroundStyle(Tema.apagado)
        }
    }

    private func horas(_ c: Carrera) -> some View {
        Bloque(titulo: "Horas totales") {
            Text(Formato.horas(c.total))
                .font(Tema.mono(52, fuerte: true))
                .foregroundStyle(Tema.texto)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            HStack(spacing: 24) {
                cifra("Vuelos", Formato.entero(c.vuelos))
                cifra("Aterrizajes", Formato.entero(c.aterrizajes))
                cifra("Noche", Formato.horas(c.noche))
                cifra("30 días", Formato.horas(c.ultimos30))
            }
        }
    }

    private func cifra(_ r: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(r.uppercased()).font(Tema.mono(10)).tracking(1.2).foregroundStyle(Tema.apagado)
            Text(v).font(Tema.mono(16, fuerte: true)).foregroundStyle(Tema.texto)
        }
    }

    private func camino(_ l: Licencia) -> some View {
        Bloque(titulo: "Camino a la \(l.meta) · RAAC \(l.seccion)") {
            Text(l.faltan > 0 ? "Te faltan \(Formato.horas(l.faltan)) h" : "Tenés las horas de la \(l.meta)")
                .font(Tema.display(22))
                .foregroundStyle(Tema.texto)
            VStack(spacing: 12) {
                ForEach(l.requisitos) { r in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(r.label).font(Tema.display(14, .medium)).foregroundStyle(Tema.tenue).lineLimit(1)
                            Spacer()
                            Text("\(r.esHoras ? Formato.horas(r.actual) : Formato.entero(Int(r.actual))) / \(r.esHoras ? Formato.horas(r.objetivo, decimales: 0) : Formato.entero(Int(r.objetivo))) \(r.unidad)")
                                .font(Tema.mono(12))
                                .foregroundStyle(r.completo ? Tema.cian : Tema.texto)
                        }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule().fill(r.completo ? Tema.cian : Tema.cian.opacity(0.7))
                                    .frame(width: g.size.width * min(1, r.objetivo > 0 ? r.actual / r.objetivo : 0))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func queda(_ q: Queda) -> some View {
        Bloque(titulo: q.modo == "pack" ? "Tu pack" : "Tu saldo") {
            if q.modo == "pack", let restan = q.restan {
                Text("\(Formato.horas(restan)) h").font(Tema.mono(34, fuerte: true)).foregroundStyle(q.poco == true ? Tema.aviso : Tema.texto)
                if let d = q.detalle { Text(d).font(Tema.display(14, .regular)).foregroundStyle(Tema.tenue) }
                if let a = q.alcanza { Text("Al ritmo de ahora, te alcanza hasta el \(a).").font(Tema.display(14, .regular)).foregroundStyle(Tema.tenue) }
            } else if let s = q.saldoTexto {
                Text(s).font(Tema.mono(34, fuerte: true)).foregroundStyle((q.saldo ?? 0) < 0 ? Tema.mal : Tema.texto)
                if let m = q.mes { Text("Este mes: \(m)").font(Tema.display(14, .regular)).foregroundStyle(Tema.tenue) }
                if let h = q.alcanzaHoras { Text("Te alcanza para unas \(h) h.").font(Tema.display(14, .regular)).foregroundStyle(Tema.tenue) }
            }
        }
    }

    private func chequeo(_ items: [ItemChequeo]) -> some View {
        Bloque(titulo: "Lista de chequeo") {
            VStack(spacing: 0) {
                ForEach(items) { i in
                    HStack {
                        Text(i.etiqueta).font(Tema.display(15, .medium)).foregroundStyle(Tema.texto)
                        Spacer()
                        Text(i.valor).font(Tema.mono(13, fuerte: true)).foregroundStyle(color(i.tono))
                    }
                    .padding(.vertical, 11)
                    .overlay(alignment: .bottom) { Rectangle().fill(Tema.linea).frame(height: 1) }
                }
            }
        }
    }

    private func ultimos(_ fajas: [Faja]) -> some View {
        Bloque(titulo: "Últimos vuelos") {
            VStack(spacing: 0) {
                ForEach(fajas) { f in
                    HStack(spacing: 14) {
                        Text(f.tipo).font(Tema.mono(10, fuerte: true)).foregroundStyle(f.tipo == "TRV" ? Tema.cian : Tema.apagado).frame(width: 30, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.ruta).font(Tema.display(16, .semibold)).foregroundStyle(Tema.texto)
                            Text([f.fecha, f.matricula, f.modelo].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(Tema.mono(11)).foregroundStyle(Tema.apagado)
                        }
                        Spacer()
                        Text(f.horas).font(Tema.mono(16, fuerte: true)).foregroundStyle(Tema.texto)
                    }
                    .padding(.vertical, 11)
                    .overlay(alignment: .bottom) { Rectangle().fill(Tema.linea).frame(height: 1) }
                }
            }
        }
    }

    private func color(_ t: Tono) -> Color {
        switch t {
        case .ok: return Tema.ok
        case .aviso: return Tema.aviso
        case .mal: return Tema.mal
        case .neutro: return Tema.tenue
        }
    }
}

/// "No pudimos leer…" con un botón para reintentar.
struct Falla: View {
    let texto: String
    let reintentar: () async -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(texto).font(Tema.display(16, .medium)).foregroundStyle(Tema.tenue)
            Button("Reintentar") { Task { await reintentar() } }
                .font(Tema.display(15))
                .foregroundStyle(Tema.cian)
        }
        .padding(.top, 60)
    }
}
