import Charts
import MapKit
import SwiftUI

/// Tu año en vuelo (web: `/dashboard/summary/tu-ano`, `historias.tsx`): historias a pantalla completa
/// con las cifras de `lib/tu-ano.ts`, que llegan ya calculadas en `/api/app/resumen`. Tocar a la
/// derecha avanza, a la izquierda vuelve, mantener pausa. La última comparte la imagen de la web
/// (satori, con los números de la sesión: invariante 10).
struct TuAnoView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var cerrar
    @State private var respuesta: TuAnoRespuesta
    @State private var indice = 0
    @State private var avance: Double = 0
    @State private var pausa = false
    @State private var cargandoAnio = false
    private let reloj = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    private let duracion: Double = 6

    init(inicial: TuAnoRespuesta) { _respuesta = State(initialValue: inicial) }

    private var t: TuAno { respuesta.datos }
    private var historias: [Historia] { Historia.de(t) }

    var body: some View {
        let h = historias[min(indice, historias.count - 1)]
        ZStack {
            Fondo(paleta: h.paleta).ignoresSafeArea()
            VStack(spacing: 0) {
                barras
                encabezado
                h.contenido(t, contexto)
                    .id("\(t.anio)-\(indice)")
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.04)), removal: .opacity))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, 26)
                    .padding(.bottom, 24)
            }
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pausa = true }
                .onEnded { v in
                    pausa = false
                    if v.translation.height > 120 { cerrar(); return }
                    guard abs(v.translation.width) < 30, abs(v.translation.height) < 30 else { return }
                    if v.location.x < UIScreen.main.bounds.width * 0.3 { ir(-1) } else { ir(1) }
                }
        )
        .onReceive(reloj) { _ in
            guard !pausa, !h.esCierre else { return }
            avance += 0.05 / duracion
            if avance >= 1 { ir(1) }
        }
        .statusBarHidden()
        .preferredColorScheme(.dark)
    }

    private var contexto: Contexto {
        Contexto(anios: respuesta.anios, cambiarAnio: { a in Task { await cambiar(a) } }, cargando: cargandoAnio, cerrar: { cerrar() })
    }

    private func ir(_ paso: Int) {
        let siguiente = indice + paso
        if siguiente >= historias.count { cerrar(); return }
        withAnimation(.easeOut(duration: 0.35)) { indice = max(0, siguiente) }
        avance = 0
    }

    private func cambiar(_ anio: Int) async {
        guard anio != t.anio else { return }
        cargandoAnio = true
        defer { cargandoAnio = false }
        if let nuevo = try? await sesion.resumen(anio: anio).tuAno {
            withAnimation(.easeOut(duration: 0.35)) { respuesta = nuevo; indice = 0 }
            avance = 0
        }
    }

    private var barras: some View {
        HStack(spacing: 4) {
            ForEach(historias.indices, id: \.self) { i in
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.25))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: g.size.width * (i < indice ? 1 : i == indice ? avance : 0))
                        }
                }
                .frame(height: 2.5)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    private var encabezado: some View {
        HStack {
            Image("Isotipo").resizable().scaledToFit().frame(width: 18, height: 18)
            Text("Tu \(String(t.anio)) en vuelo").font(Tema.mono(12, .semibold))
            if pausa { Text("· en pausa").font(Tema.mono(12)).foregroundStyle(.white.opacity(0.6)) }
            Spacer()
            Button { cerrar() } label: { Image(systemName: "xmark").font(.headline).padding(8) }
                .accessibilityLabel("Cerrar")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }
}

// MARK: - Historias

struct Contexto {
    let anios: [Int]
    let cambiarAnio: (Int) -> Void
    let cargando: Bool
    let cerrar: () -> Void
}

struct Paleta {
    let base: Color
    let manchas: [Color]
    static func hex(_ h: UInt32) -> Color { Color(red: Double((h >> 16) & 0xFF) / 255, green: Double((h >> 8) & 0xFF) / 255, blue: Double(h & 0xFF) / 255) }
}

private struct Historia {
    let paleta: Paleta
    var esCierre = false
    let contenido: (TuAno, Contexto) -> AnyView

    static func de(_ t: TuAno) -> [Historia] {
        let p = Paleta.hex
        var h: [Historia] = []
        h.append(Historia(paleta: Paleta(base: p(0x0B0D10), manchas: [p(0x0EA5E9), p(0x6366F1), p(0x0F172A)])) { t, c in AnyView(Portada(t: t, c: c)) })
        h.append(Historia(paleta: Paleta(base: p(0x0C1A26), manchas: [p(0x38BDF8), p(0x0369A1), p(0x22D3EE)])) { t, _ in
            AnyView(Gran(rotulo: "Volaste", valor: Formato.horas(t.horas), unidad: "horas", pie: t.simulador.map { "Y \(Formato.horas($0.horas)) h más de simulador, que van aparte." }))
        })
        h.append(Historia(paleta: Paleta(base: p(0x1A0F2E), manchas: [p(0xA855F7), p(0xEC4899), p(0x312E81)])) { t, _ in AnyView(Vuelos(t: t)) })
        if !t.mapa.puntos.isEmpty {
            h.append(Historia(paleta: Paleta(base: p(0x08131D), manchas: [p(0x14B8A6), p(0x0EA5E9), p(0x0F172A)])) { t, _ in AnyView(Aerodromos(t: t)) })
        }
        if t.distanciaNm > 0 {
            h.append(Historia(paleta: Paleta(base: p(0x111827), manchas: [p(0xF59E0B), p(0xEF4444), p(0x1F2937)])) { t, _ in AnyView(Distancia(t: t)) })
        }
        if t.masLargo != nil {
            h.append(Historia(paleta: Paleta(base: p(0x0B1220), manchas: [p(0x38BDF8), p(0xA5E4FF), p(0x1E3A8A)])) { t, _ in AnyView(Largo(t: t)) })
        }
        if t.mesTop != nil {
            h.append(Historia(paleta: Paleta(base: p(0x1C0B16), manchas: [p(0xFB923C), p(0xF43F5E), p(0x4C0519)])) { t, _ in AnyView(Meses(t: t)) })
        }
        if let m = t.momento {
            h.append(Historia(paleta: Paleta(base: p(0x0F0A1F), manchas: [p(0xF472B6), p(0xFBBF24), p(0x312E81)])) { _, _ in
                AnyView(Gran(rotulo: "Tu momento del día", valor: m.nombre, unidad: nil, pie: "\(Formato.horas(m.horas)) h volando entre las \(m.rango.replacingOccurrences(of: "-", with: " y las ")) h."))
            })
        }
        if !t.aviones.isEmpty {
            h.append(Historia(paleta: Paleta(base: p(0x0A1A14), manchas: [p(0x34D399), p(0x10B981), p(0x064E3B)])) { t, _ in AnyView(Aviones(t: t)) })
        }
        if t.nocheHoras > 0 || t.ifrHoras > 0 {
            h.append(Historia(paleta: Paleta(base: p(0x05060A), manchas: [p(0x1E3A8A), p(0x6366F1), p(0x0B0D10)])) { t, _ in
                AnyView(Gran(rotulo: "Cuando se apaga el sol", valor: Formato.horas(t.nocheHoras), unidad: "horas de noche", pie: t.ifrHoras > 0 ? "Y \(Formato.horas(t.ifrHoras)) h por instrumentos." : nil))
            })
        }
        if t.hitos.horas != nil || t.hitos.ppa != nil {
            h.append(Historia(paleta: Paleta(base: p(0x1A1405), manchas: [p(0xFACC15), p(0xF59E0B), p(0x422006)])) { t, _ in AnyView(Hitos(t: t)) })
        }
        if let c = t.comparacion {
            h.append(Historia(paleta: Paleta(base: p(0x0C1A26), manchas: [p(0x22D3EE), p(0x818CF8), p(0x0F172A)])) { t, _ in
                AnyView(Gran(rotulo: "Contra \(String(c.anioAnterior))", valor: "\(c.porcentaje >= 0 ? "+" : "")\(Formato.entero(Int(c.porcentaje.rounded())))%", unidad: nil,
                             pie: "En \(String(c.anioAnterior)) volaste \(Formato.horas(c.horasAnterior)) h. Este año, \(Formato.horas(t.horas)) h."))
            })
        }
        h.append(Historia(paleta: Paleta(base: p(0x0B0D10), manchas: [p(0x38BDF8), p(0xFB923C), p(0x6366F1)]), esCierre: true) { t, c in AnyView(Cierre(t: t, c: c)) })
        return h
    }
}

/// Tres manchas difusas que se mueven despacio, como la aurora de la web.
private struct Fondo: View {
    let paleta: Paleta
    @State private var mover = false
    var body: some View {
        GeometryReader { g in
            ZStack {
                paleta.base
                ForEach(paleta.manchas.indices, id: \.self) { i in
                    Circle().fill(paleta.manchas[i].opacity(0.55))
                        .frame(width: g.size.width * 0.9)
                        .blur(radius: 90)
                        .offset(x: (i == 1 ? 1 : -1) * g.size.width * (mover ? 0.25 : 0.05),
                                y: g.size.height * ([-0.3, 0.25, 0.05][i] + (mover ? 0.06 : -0.06)))
                }
            }
            .animation(.easeInOut(duration: 7).repeatForever(autoreverses: true), value: mover)
            .animation(.easeInOut(duration: 0.6), value: paleta.base)
        }
        .onAppear { mover = true }
    }
}

private extension View {
    func rotuloHistoria() -> some View { font(Tema.mono(13, .semibold)).kerning(1.5).foregroundStyle(.white.opacity(0.7)) }
}

private struct Gran: View {
    let rotulo: String
    let valor: String
    let unidad: String?
    let pie: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer()
            Text(rotulo.uppercased()).rotuloHistoria()
            Text(valor).font(Tema.display(96, .heavy)).minimumScaleFactor(0.4).lineLimit(1).kerning(-3)
            if let unidad { Text(unidad).font(Tema.display(30, .bold)).foregroundStyle(.white.opacity(0.85)) }
            if let pie { Text(pie).font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.75)).padding(.top, 6) }
            Spacer(); Spacer()
        }
    }
}

private struct Portada: View {
    let t: TuAno
    let c: Contexto
    @State private var visto = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("TU AÑO EN VUELO").rotuloHistoria()
            VStack(alignment: .leading, spacing: -6) {
                Text("Tu \(String(t.anio))").font(Tema.display(64, .heavy))
                Text("en vuelo").font(Tema.display(64, .heavy)).foregroundStyle(Tema.cian)
            }
            .kerning(-2)
            .opacity(visto ? 1 : 0).offset(y: visto ? 0 : 24)
            Text("Lo que volaste este año, en tus números.").font(.title3).foregroundStyle(.white.opacity(0.75))
            if !t.mapa.puntos.isEmpty {
                Text(t.mapa.puntos.prefix(5).map(\.codigo).joined(separator: "  ·  "))
                    .font(Tema.mono(13)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer()
            if c.anios.count > 1 {
                HStack(spacing: 8) {
                    ForEach(c.anios, id: \.self) { a in
                        Button(String(a)) { c.cambiarAnio(a) }
                            .font(Tema.mono(13, .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(a == t.anio ? Color.white : Color.white.opacity(0.12)))
                            .foregroundStyle(a == t.anio ? Color.black : Color.white)
                    }
                    if c.cargando { ProgressView().tint(.white) }
                }
            }
            Text("Tocá para seguir →").font(Tema.mono(12)).foregroundStyle(.white.opacity(0.55))
        }
        .onAppear { withAnimation(.spring(duration: 0.8).delay(0.1)) { visto = true } }
    }
}

private struct Vuelos: View {
    let t: TuAno
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            Text("EN EL AIRE").rotuloHistoria()
            Text("\(Formato.entero(t.vuelos)) vuelos").font(Tema.display(64, .heavy)).minimumScaleFactor(0.5).lineLimit(1)
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 18) {
                GridRow {
                    dato(Formato.entero(t.aterrizajes), "aterrizajes")
                    dato(Formato.entero(t.dias), "días volando")
                }
                GridRow {
                    dato(Formato.entero(t.aerodromos), "aeródromos")
                    dato(t.vuelos > 0 ? Formato.horas(t.horas / Double(t.vuelos)) : "–", "h por vuelo")
                }
            }
            Spacer(); Spacer()
        }
    }
    private func dato(_ v: String, _ r: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(Tema.numero(40, .heavy))
            Text(r).font(.subheadline).foregroundStyle(.white.opacity(0.7))
        }
    }
}

private struct Aerodromos: View {
    let t: TuAno
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("TU MAPA").rotuloHistoria().padding(.top, 20)
            Text("\(Formato.entero(t.aerodromos)) \(t.aerodromos == 1 ? "aeródromo" : "aeródromos")").font(Tema.display(44, .heavy))
            Map(interactionModes: []) {
                ForEach(Array(t.mapa.tramos.enumerated()), id: \.offset) { _, tramo in
                    if tramo.count == 2, tramo[0] < t.mapa.puntos.count, tramo[1] < t.mapa.puntos.count {
                        MapPolyline(coordinates: [coord(t.mapa.puntos[tramo[0]]), coord(t.mapa.puntos[tramo[1]])], contourStyle: .geodesic)
                            .stroke(Tema.cian.opacity(0.7), lineWidth: 1.5)
                    }
                }
                ForEach(t.mapa.puntos, id: \.self) { p in
                    Annotation(p.codigo, coordinate: coord(p)) {
                        Circle().fill(.white).frame(width: 7, height: 7).shadow(color: Tema.cian, radius: 6)
                    }
                }
            }
            .mapStyle(.imagery(elevation: .flat))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(maxHeight: 420)
            if let b = t.base {
                Text("Tu base: \(b.codigo), \(b.nombre). \(b.visitas) visitas.").font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
        }
    }
    private func coord(_ p: TuAno.Punto) -> CLLocationCoordinate2D { .init(latitude: p.lat, longitude: p.lon) }
}

private struct Distancia: View {
    let t: TuAno
    var body: some View {
        let vuelta = t.distanciaNm / 21_639
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text("RECORRISTE").rotuloHistoria()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Formato.entero(Int(t.distanciaNm.rounded()))).font(Tema.display(84, .heavy)).minimumScaleFactor(0.4).lineLimit(1)
                Text("NM").font(Tema.mono(20, .semibold))
            }
            Text(vuelta >= 1 ? "\(Formato.horas(vuelta)) vueltas al mundo." : "El \(Formato.entero(Int((vuelta * 100).rounded())))% de una vuelta al mundo.")
                .font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.15)).overlay(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [Paleta.hex(0xF59E0B), Paleta.hex(0xEF4444)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: g.size.width * min(1, vuelta.truncatingRemainder(dividingBy: 1) == 0 && vuelta > 0 ? 1 : vuelta.truncatingRemainder(dividingBy: 1)))
                }
            }
            .frame(height: 10)
            Spacer(); Spacer()
        }
    }
}

private struct Largo: View {
    let t: TuAno
    var body: some View {
        let l = t.masLargo!
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text("TU VUELO MÁS LARGO").rotuloHistoria()
            Text(Formato.horas(l.horas) + " h").font(Tema.display(84, .heavy))
            Text(l.ruta.replacingOccurrences(of: " ", with: " → ")).font(Tema.mono(22, .semibold)).foregroundStyle(Tema.cian)
            if let f = TuAnoFecha.larga(l.fecha) { Text("El \(f).").font(.title3).foregroundStyle(.white.opacity(0.75)) }
            if l.local { Text("Un local que no terminaba más.").font(.subheadline).foregroundStyle(.white.opacity(0.6)) }
            Spacer(); Spacer()
        }
    }
}

private struct Meses: View {
    let t: TuAno
    private let nombres = ["E", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    var body: some View {
        let m = t.mesTop!
        let tope = t.horasPorMes.max() ?? 0
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text("TU MES").rotuloHistoria()
            Text(m.nombre.capitalizandoPrimera).font(Tema.display(72, .heavy)).minimumScaleFactor(0.5).lineLimit(1)
            Text("\(Formato.horas(m.horas)) h en un solo mes.").font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            Chart(Array(t.horasPorMes.enumerated()), id: \.offset) { i, h in
                BarMark(x: .value("Mes", nombres[i] + String(repeating: " ", count: i)), y: .value("Horas", h))
                    .foregroundStyle(h == tope && tope > 0 ? Color.white : Color.white.opacity(0.35))
                    .cornerRadius(4)
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks { v in AxisValueLabel { Text((v.as(String.self) ?? "").trimmingCharacters(in: .whitespaces)).foregroundStyle(.white.opacity(0.7)) } } }
            .frame(height: 200)
            Spacer()
        }
    }
}

private struct Aviones: View {
    let t: TuAno
    var body: some View {
        let tope = t.aviones.map(\.horas).max() ?? 1
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("TUS AVIONES").rotuloHistoria()
            if let a = t.avion {
                Text(a.tipo).font(Tema.display(48, .heavy)).minimumScaleFactor(0.5).lineLimit(2)
                Text("\(Formato.horas(a.horas)) h en \(Formato.entero(a.vuelos)) vuelos.").font(.title3).foregroundStyle(.white.opacity(0.8))
            }
            VStack(spacing: 12) {
                ForEach(t.aviones.prefix(5), id: \.self) { a in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(a.matricula).font(Tema.mono(15, .semibold))
                            Text(a.tipo).font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                            Spacer()
                            Text("\(Formato.horas(a.horas)) h").font(Tema.numero(15, .semibold))
                        }
                        GeometryReader { g in
                            Capsule().fill(.white.opacity(0.12)).overlay(alignment: .leading) {
                                Capsule().fill(Color.white).frame(width: g.size.width * a.horas / max(tope, 0.1))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
            .padding(.top, 8)
            Spacer(); Spacer()
        }
    }
}

private struct Hitos: View {
    let t: TuAno
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("HITOS").rotuloHistoria()
            if let h = t.hitos.horas {
                Text("Pasaste las \(Formato.entero(Int(h))) horas").font(Tema.display(48, .heavy)).fixedSize(horizontal: false, vertical: true)
            }
            if let p = t.hitos.ppa {
                Label("Rendiste la PPA\(TuAnoFecha.larga(p.fecha).map { " el \($0)" } ?? "").", systemImage: "rosette")
                    .font(.title3.weight(.semibold)).foregroundStyle(Paleta.hex(0xFACC15))
            }
            Spacer(); Spacer()
        }
    }
}

private struct Cierre: View {
    @EnvironmentObject var sesion: Sesion
    let t: TuAno
    let c: Contexto
    @State private var esquema = "noche"
    @State private var imagen: URL?
    @State private var cargando = false
    @State private var error: String?
    private let esquemas: [(String, String, Color)] = [("noche", "Noche", Paleta.hex(0x38BDF8)), ("atardecer", "Atardecer", Paleta.hex(0xFB923C)), ("cielo", "Cielo", Paleta.hex(0xBAE6FD))]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("ESO FUE TU AÑO").rotuloHistoria()
            Text("\(Formato.horas(t.horas)) h en \(Formato.entero(t.vuelos)) vuelos").font(Tema.display(44, .heavy)).fixedSize(horizontal: false, vertical: true)
            Text("Mandala al grupo del aeroclub o subila a tus historias.").font(.title3).foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 8) {
                ForEach(esquemas, id: \.0) { e in
                    Button { esquema = e.0; imagen = nil } label: {
                        HStack(spacing: 6) {
                            Circle().fill(e.2).frame(width: 10, height: 10)
                            Text(e.1).font(Tema.mono(12, .semibold))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(esquema == e.0 ? Color.white.opacity(0.22) : Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(esquema == e.0 ? Color.white.opacity(0.6) : .clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            Group {
                if let imagen {
                    ShareLink(item: imagen, preview: SharePreview("Mi \(String(t.anio)) en vuelo", image: Image(systemName: "airplane"))) {
                        Label("Compartir la imagen", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Capsule().fill(Tema.cian)).foregroundStyle(Tema.noche)
                            .font(.headline)
                    }
                } else {
                    Button { Task { await armar() } } label: {
                        HStack { if cargando { ProgressView().tint(Tema.noche) }; Text(cargando ? "Armando la imagen…" : "Armar la imagen para compartir") }
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Capsule().fill(Color.white)).foregroundStyle(Tema.noche)
                            .font(.headline)
                    }
                    .disabled(cargando)
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Tema.mal) }
            Text("Lleva las matrículas de tus aviones, no tu nombre.").font(.footnote).foregroundStyle(.white.opacity(0.55))
            Spacer()
            Button("Cerrar") { c.cerrar() }.font(Tema.mono(13, .semibold)).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity)
        }
    }

    private func armar() async {
        cargando = true
        defer { cargando = false }
        do {
            imagen = try await sesion.imagenTuAno(anio: t.anio, esquema: esquema)
            error = nil
        } catch {
            self.error = "No pudimos armar la imagen. Probá de nuevo."
        }
    }
}

/// "2026-03-14" → "14 de marzo".
enum TuAnoFecha {
    static func larga(_ iso: String) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(iso.prefix(10))) else { return nil }
        f.dateFormat = "d 'de' MMMM"
        return f.string(from: d)
    }
}
