import SwiftUI

/// Los tildes de una checklist, en el dispositivo (`UserDefaults`, como el `localStorage` de la web):
/// se reinician solos si pasan más de 12 h desde el último cambio, porque es un vuelo nuevo.
enum TildesChecklist {
    private struct Guardado: Codable { let t: Double; let claves: [String] }
    static let docePoras: TimeInterval = 12 * 3600
    private static func clave(_ id: String) -> String { "vector-checklist:\(id)" }

    static func leer(_ id: String, validas: Set<String>, ahora: Date = .now) -> Set<String> {
        guard let d = UserDefaults.standard.data(forKey: clave(id)),
              let g = try? JSONDecoder().decode(Guardado.self, from: d),
              ahora.timeIntervalSince1970 - g.t <= docePoras else { return [] }
        return Set(g.claves).intersection(validas)
    }

    static func guardar(_ id: String, _ tildes: Set<String>, ahora: Date = .now) {
        if tildes.isEmpty { UserDefaults.standard.removeObject(forKey: clave(id)); return }
        let g = Guardado(t: ahora.timeIntervalSince1970, claves: Array(tildes))
        if let d = try? JSONEncoder().encode(g) { UserDefaults.standard.set(d, forKey: clave(id)) }
    }
}

/// Lo que se tilda de una sección: los pasos y los sub-pasos de los pasos (no las notas). Las claves son
/// las de `claveDeItem` de la web: `sección.elemento` y `sección.elemento.sub`.
private func clavesTildables(_ s: SeccionChecklist, _ i: Int) -> [String] {
    var out: [String] = []
    for (j, e) in s.elementos.enumerated() where e.esPaso {
        out.append("\(i).\(j)")
        for k in e.sub.indices { out.append("\(i).\(j).\(k)") }
    }
    return out
}

/// "Master Aviónica: OFF" → etiqueta y valor, cortando en el primer ":" (`partirPaso` de la web).
private func partirPaso(_ t: String) -> (String, String?) {
    guard let i = t.firstIndex(of: ":") else { return (t.trimmingCharacters(in: .whitespaces), nil) }
    let valor = t[t.index(after: i)...].trimmingCharacters(in: .whitespaces)
    return (t[..<i].trimmingCharacters(in: .whitespaces), valor.isEmpty ? nil : valor)
}

/// Una checklist para usar en cabina: pasos grandes, tocar la fila entera tilda y destilda, progreso
/// por sección y los tildes guardados en el teléfono. **Es lo que cargó el piloto, tal cual**: Vector no
/// inventa ni completa procedimientos. En iPad horizontal el índice de secciones queda a la izquierda.
///
/// Para la pantalla de vuelo: `UsarChecklistView(checklist: c)`.
struct UsarChecklistView: View {
    let checklist: ChecklistApp
    /// En la vista previa del editor los tildes no se guardan ni se leen.
    var vistaPrevia = false

    @Environment(\.horizontalSizeClass) private var ancho
    @State private var tildes: Set<String> = []
    @State private var cargado = false
    @State private var confirmarReinicio = false

    private var secciones: [SeccionChecklist] { checklist.estructura.secciones }
    private var tildables: [[String]] { secciones.enumerated().map { clavesTildables($0.element, $0.offset) } }
    private var total: Int { tildables.reduce(0) { $0 + $1.count } }
    private func completa(_ i: Int) -> Bool { !tildables[i].isEmpty && tildables[i].allSatisfy(tildes.contains) }
    private func hechos(_ i: Int) -> Int { tildables[i].filter(tildes.contains).count }

    var body: some View {
        Group {
            if secciones.isEmpty {
                ContentUnavailableView("Checklist vacía", systemImage: "checklist", description: Text("Todavía no tiene pasos. Editala para cargarla."))
            } else {
                ScrollViewReader { lector in
                    if ancho == .regular { dosColumnas(lector) } else { unaColumna(lector) }
                }
            }
        }
        .onAppear(perform: cargar)
        .onChange(of: checklist) { cargar() }
        .confirmationDialog("¿Reiniciar la checklist?", isPresented: $confirmarReinicio, titleVisibility: .visible) {
            Button("Destildar todo", role: .destructive) { reiniciar() }
        } message: {
            Text("Se destildan todos los pasos.")
        }
    }

    // MARK: Disposición

    private func unaColumna(_ lector: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                progreso
                if secciones.count > 1 { chips(lector) }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Tema.noche)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
            ScrollView {
                pasos(lector).padding(.horizontal, 16).padding(.bottom, 40)
            }
        }
    }

    private func dosColumnas(_ lector: ScrollViewProxy) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    progreso.padding(.bottom, 10)
                    ForEach(secciones.indices, id: \.self) { i in
                        Button { withAnimation { lector.scrollTo("seccion-\(i)", anchor: .top) } } label: {
                            HStack(spacing: 10) {
                                Image(systemName: completa(i) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(completa(i) ? Tema.cian : .secondary)
                                Text(secciones[i].titulo ?? "Introducción").font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                                Spacer(minLength: 4)
                                if !tildables[i].isEmpty {
                                    Text("\(hechos(i))/\(tildables[i].count)").font(Tema.mono(12)).foregroundStyle(.secondary)
                                }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .frame(width: 300)
            .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.5) }
            ScrollView {
                pasos(lector).padding(.horizontal, 28).padding(.bottom, 60).frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Piezas

    private var progreso: some View {
        HStack(spacing: 12) {
            ProgressView(value: Double(tildes.count), total: Double(max(total, 1)))
                .tint(Tema.cian)
                .accessibilityLabel("Avance de la checklist")
                .accessibilityValue("\(tildes.count) de \(total)")
            Text("\(tildes.count)/\(total)").font(Tema.mono(12, .semibold)).foregroundStyle(.secondary)
            if !tildes.isEmpty {
                Button { confirmarReinicio = true } label: {
                    Label("Reiniciar", systemImage: "arrow.counterclockwise").font(Tema.mono(11, .semibold)).labelStyle(.titleAndIcon)
                }
                .tint(Tema.cian)
                .frame(minHeight: 44)
            }
        }
    }

    private func chips(_ lector: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(secciones.indices, id: \.self) { i in
                    Button { withAnimation { lector.scrollTo("seccion-\(i)", anchor: .top) } } label: {
                        HStack(spacing: 6) {
                            if completa(i) { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                            Text(secciones[i].titulo ?? "Introducción").font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        .foregroundStyle(completa(i) ? Tema.cian : .secondary)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .overlay(Capsule().stroke(completa(i) ? Tema.cian.opacity(0.5) : Color.white.opacity(0.12), lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func pasos(_ lector: ScrollViewProxy) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(secciones.indices, id: \.self) { i in
                let s = secciones[i]
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(s.titulo ?? "Introducción").font(Tema.display(22)).foregroundStyle(completa(i) ? Tema.cian : .primary)
                        Spacer()
                        if !tildables[i].isEmpty {
                            Text("\(hechos(i))/\(tildables[i].count)").font(Tema.mono(12, .semibold)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, i == 0 ? 14 : 30).padding(.bottom, 8)
                    .id("seccion-\(i)")
                    .accessibilityAddTraits(.isHeader)
                    ForEach(Array(s.elementos.enumerated()), id: \.offset) { j, e in
                        if e.esPaso { fila(i, j, e, lector) } else { nota(e.texto) }
                    }
                }
            }
        }
    }

    private func nota(_ t: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(Tema.aviso)
            Text(t).font(.callout).foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fila(_ i: Int, _ j: Int, _ e: ElementoChecklist, _ lector: ScrollViewProxy) -> some View {
        let k = "\(i).\(j)"
        let (etiqueta, valor) = partirPaso(e.texto)
        return VStack(alignment: .leading, spacing: 0) {
            Button { alternar(k, seccion: i, lector: lector) } label: {
                HStack(spacing: 14) {
                    Image(systemName: tildes.contains(k) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 28))
                        .foregroundStyle(tildes.contains(k) ? Tema.cian : Color.white.opacity(0.35))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(etiqueta).font(.system(size: 19, weight: .semibold))
                            .strikethrough(tildes.contains(k), color: .secondary)
                            .foregroundStyle(tildes.contains(k) ? .secondary : .primary)
                        if let valor { Text(valor).font(Tema.mono(15, .semibold)).foregroundStyle(Tema.cian) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .frame(minHeight: 60)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([etiqueta, valor].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(tildes.contains(k) ? "Hecho" : "Sin hacer")
            .accessibilityAddTraits(.isButton)
            ForEach(Array(e.sub.enumerated()), id: \.offset) { n, sub in
                let ks = "\(k).\(n)"
                Button { alternar(ks, seccion: i, lector: lector) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: tildes.contains(ks) ? "checkmark.square.fill" : "square")
                            .font(.system(size: 22))
                            .foregroundStyle(tildes.contains(ks) ? Tema.cian : Color.white.opacity(0.35))
                        Text("\(String(UnicodeScalar(UInt8(65 + n % 26)))). \(sub)").font(.system(size: 17))
                            .foregroundStyle(tildes.contains(ks) ? .secondary : .primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 42).frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(sub)
                .accessibilityValue(tildes.contains(ks) ? "Hecho" : "Sin hacer")
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 0.5) }
    }

    // MARK: Estado

    private func cargar() {
        let validas = Set(tildables.flatMap { $0 })
        tildes = vistaPrevia ? [] : TildesChecklist.leer(checklist.id, validas: validas)
        cargado = true
    }

    private func alternar(_ k: String, seccion: Int, lector: ScrollViewProxy) {
        let estabaCompleta = completa(seccion)
        if tildes.contains(k) { tildes.remove(k) } else { tildes.insert(k) }
        if !vistaPrevia { TildesChecklist.guardar(checklist.id, tildes) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if completa(seccion), !estabaCompleta {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            // Al completar una sección se baja sola al título de la siguiente, como en la web.
            if seccion + 1 < secciones.count { withAnimation { lector.scrollTo("seccion-\(seccion + 1)", anchor: .top) } }
        }
    }

    private func reiniciar() {
        tildes = []
        if !vistaPrevia { TildesChecklist.guardar(checklist.id, []) }
    }
}
