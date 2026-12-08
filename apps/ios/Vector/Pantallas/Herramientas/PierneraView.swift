import SwiftUI
import PencilKit
import UniformTypeIdentifiers

// La piernera: hojas para escribir a mano con el dedo o el lápiz (PencilKit), guardadas en el
// dispositivo. Es la libreta de la pierna: ATIS, frecuencias, horas. No lleva ningún dato de Vector.

// MARK: - Modelo y almacén

enum PlantillaPiernera: String, Codable, CaseIterable, Identifiable {
    case blanco, renglones, vuelo
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .blanco: return "En blanco"
        case .renglones: return "Renglones"
        case .vuelo: return "Para el vuelo"
        }
    }
    var icono: String {
        switch self {
        case .blanco: return "square"
        case .renglones: return "text.alignleft"
        case .vuelo: return "rectangle.split.2x2"
        }
    }
}

struct HojaPiernera: Codable, Identifiable, Hashable {
    let id: UUID
    var titulo: String
    let creada: Date
    var plantilla: PlantillaPiernera
    /// El ancho (en puntos) con el que se escribió: si la pantalla cambia, el trazo se escala.
    var ancho: Double
}

/// Las hojas en `Application Support/Piernera`: un índice y un `.drawing` por hoja. Nada sale del teléfono.
@MainActor
final class AlmacenPiernera: ObservableObject {
    @Published private(set) var hojas: [HojaPiernera] = []
    private let carpeta: URL

    init() {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        carpeta = base.appending(path: "Piernera", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: indice), let h = try? JSONDecoder().decode([HojaPiernera].self, from: d) {
            hojas = h.sorted { $0.creada > $1.creada }
        }
    }

    private var indice: URL { carpeta.appending(path: "hojas.json") }
    private func archivo(_ id: UUID) -> URL { carpeta.appending(path: "\(id.uuidString).drawing") }

    private func guardarIndice() {
        if let d = try? JSONEncoder().encode(hojas) { try? d.write(to: indice, options: .atomic) }
    }

    func crear(_ plantilla: PlantillaPiernera) -> HojaPiernera {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.dateFormat = "d 'de' MMM, HH:mm"
        let h = HojaPiernera(id: UUID(), titulo: "Hoja del \(f.string(from: .now))", creada: .now, plantilla: plantilla, ancho: 0)
        hojas.insert(h, at: 0)
        guardarIndice()
        return h
    }

    func dibujo(_ h: HojaPiernera) -> PKDrawing {
        guard let d = try? Data(contentsOf: archivo(h.id)), let dib = try? PKDrawing(data: d) else { return PKDrawing() }
        return dib
    }

    func guardar(_ id: UUID, dibujo: PKDrawing, ancho: Double) {
        try? dibujo.dataRepresentation().write(to: archivo(id), options: .atomic)
        if let i = hojas.firstIndex(where: { $0.id == id }), hojas[i].ancho != ancho {
            hojas[i].ancho = ancho
            guardarIndice()
        }
    }

    func renombrar(_ id: UUID, _ titulo: String) {
        guard let i = hojas.firstIndex(where: { $0.id == id }) else { return }
        hojas[i].titulo = titulo
        guardarIndice()
    }

    func borrar(_ h: HojaPiernera) {
        try? FileManager.default.removeItem(at: archivo(h.id))
        hojas.removeAll { $0.id == h.id }
        guardarIndice()
    }
}

// MARK: - Fondo y exportación

/// El fondo de la hoja: líneas y rótulos fijos, sin datos. Se dibuja igual en pantalla (tinta clara
/// sobre la noche) y al exportar (tinta oscura sobre blanco).
enum FondoPiernera {
    static func dibujar(_ p: PlantillaPiernera, en ctx: CGContext, tamano: CGSize, tinta: UIColor) {
        let linea = tinta.withAlphaComponent(0.22)
        let rotulo = tinta.withAlphaComponent(0.55)
        ctx.setStrokeColor(linea.cgColor)
        ctx.setLineWidth(0.8)
        func raya(_ y: CGFloat, _ x0: CGFloat = 16, _ x1: CGFloat? = nil) {
            ctx.move(to: CGPoint(x: x0, y: y)); ctx.addLine(to: CGPoint(x: x1 ?? tamano.width - 16, y: y)); ctx.strokePath()
        }
        func texto(_ t: String, _ x: CGFloat, _ y: CGFloat) {
            let a: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: 10, weight: .semibold), .foregroundColor: rotulo, .kern: 1.2]
            (t as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: a)
        }
        switch p {
        case .blanco: break
        case .renglones:
            var y: CGFloat = 44
            while y < tamano.height - 16 { raya(y); y += 34 }
        case .vuelo:
            // Cuatro bloques con su rótulo y renglones para escribir: nada precargado.
            let bloques: [(String, CGFloat)] = [("ATIS", 0.0), ("FRECUENCIAS", 0.22), ("HORAS", 0.50), ("NOTAS", 0.70)]
            for (nombre, f) in bloques {
                let y0 = tamano.height * f + 14
                texto(nombre, 16, y0)
                var y = y0 + 40
                let fin = tamano.height * (f == 0.70 ? 1.0 : (bloques.first { $0.1 > f }?.1 ?? 1.0)) - 10
                while y < fin { raya(y); y += 32 }
                if f > 0 { ctx.setStrokeColor(tinta.withAlphaComponent(0.35).cgColor); raya(tamano.height * f - 2); ctx.setStrokeColor(linea.cgColor) }
            }
        }
    }
}

/// La vista de fondo que va debajo del lienzo transparente.
private final class VistaFondo: UIView {
    var plantilla: PlantillaPiernera = .blanco { didSet { setNeedsDisplay() } }
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = UIColor(Tema.noche); isOpaque = true; contentMode = .redraw }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        FondoPiernera.dibujar(plantilla, en: ctx, tamano: bounds.size, tinta: .white)
    }
}

/// Una hoja lista para compartir: fondo blanco, tinta oscura. Se arma recién cuando se comparte.
struct HojaExportable: Transferable, @unchecked Sendable {
    /// Lo escrito se lee del lienzo al compartir, no al abrir el menú.
    let control: ControlLienzo
    let plantilla: PlantillaPiernera

    @MainActor private func imagen() -> UIImage {
        let ancho = max(control.ancho, 300)
        let t = CGSize(width: ancho, height: ancho * 4 / 3)
        let dib = control.dibujo
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 3
        return UIGraphicsImageRenderer(size: t, format: fmt).image { r in
            UIColor.white.setFill(); r.fill(CGRect(origin: .zero, size: t))
            FondoPiernera.dibujar(plantilla, en: r.cgContext, tamano: t, tinta: .black)
            // La tinta es negra "adaptable": en claro se ve negra sobre el blanco.
            var img = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent { img = dib.image(from: CGRect(origin: .zero, size: t), scale: 3) }
            img.draw(in: CGRect(origin: .zero, size: t))
        }
    }

    @MainActor func png() -> Data { imagen().pngData() ?? Data() }

    @MainActor func pdf() -> Data {
        let img = imagen()
        let t = img.size
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: t)).pdfData { r in
            r.beginPage()
            img.draw(in: CGRect(origin: .zero, size: t))
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { h in await MainActor.run { h.png() } }
    }
}

/// Lo mismo en PDF.
struct HojaExportablePDF: Transferable, @unchecked Sendable {
    let hoja: HojaExportable
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { h in await MainActor.run { h.hoja.pdf() } }
    }
}

// MARK: - Lista

struct PierneraView: View {
    @StateObject private var almacen = AlmacenPiernera()
    @State private var abierta: HojaPiernera?

    var body: some View {
        Group {
            if almacen.hojas.isEmpty {
                ContentUnavailableView {
                    Label("Sin hojas", systemImage: "pencil.and.scribble")
                } description: {
                    Text("Escribí a mano con el dedo o el lápiz: ATIS, frecuencias, horas. Se guarda en el teléfono.")
                } actions: {
                    menuNueva { Text("Nueva hoja") }.buttonStyle(.borderedProminent).tint(Tema.cian).foregroundStyle(Tema.noche)
                }
            } else {
                List {
                    ForEach(almacen.hojas) { h in
                        Button { abierta = h } label: {
                            HStack(spacing: 12) {
                                Image(systemName: h.plantilla.icono).foregroundStyle(Tema.cian).frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.titulo).font(.headline)
                                    Text(h.plantilla.nombre).font(Tema.mono(12)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                            }
                            .frame(minHeight: 52).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .swipeActions { Button("Borrar", role: .destructive) { almacen.borrar(h) } }
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
            }
        }
        .background(Tema.noche)
        .navigationTitle("Piernera")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                menuNueva { Image(systemName: "plus") }.accessibilityLabel("Nueva hoja")
            }
        }
        .fullScreenCover(item: $abierta) { h in
            NavigationStack { HojaPierneraView(hoja: h, almacen: almacen) }
        }
    }

    private func menuNueva<L: View>(@ViewBuilder _ etiqueta: () -> L) -> some View {
        Menu {
            ForEach(PlantillaPiernera.allCases) { p in
                Button { abierta = almacen.crear(p) } label: { Label(p.nombre, systemImage: p.icono) }
            }
        } label: { etiqueta() }
    }
}

// MARK: - Una hoja

struct HojaPierneraView: View {
    let hoja: HojaPiernera
    @ObservedObject var almacen: AlmacenPiernera
    @Environment(\.dismiss) private var cerrar
    @StateObject private var control = ControlLienzo()
    @State private var titulo = ""
    @State private var confirmarLimpiar = false
    @State private var confirmarBorrar = false
    private var esIPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        GeometryReader { geo in
            let ancho = min(geo.size.width, 700)
            ScrollView {
                LienzoPiernera(hoja: hoja, ancho: ancho, almacen: almacen, control: control, conSelector: esIPad)
                    .frame(width: ancho, height: ancho * 4 / 3)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .frame(maxWidth: .infinity)
            }
            .scrollDisabled(ancho * 4 / 3 <= geo.size.height)
        }
        .background(Tema.noche)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                TextField("Título", text: $titulo)
                    .multilineTextAlignment(.center).font(.headline).submitLabel(.done)
                    .onSubmit { almacen.renombrar(hoja.id, titulo) }
                    .frame(maxWidth: 260)
            }
            ToolbarItem(placement: .topBarLeading) { Button("Listo") { control.guardarYa(); almacen.renombrar(hoja.id, titulo); cerrar() } }
            ToolbarItem(placement: .topBarTrailing) { compartir }
            ToolbarItemGroup(placement: .bottomBar) {
                if !esIPad {
                    Button { control.usar(.lapiz) } label: { Image(systemName: "pencil.tip") }.accessibilityLabel("Lápiz")
                    Button { control.usar(.marcador) } label: { Image(systemName: "highlighter") }.accessibilityLabel("Marcador")
                    Button { control.usar(.borrador) } label: { Image(systemName: "eraser") }.accessibilityLabel("Borrador")
                    Spacer()
                }
                Button { control.deshacer() } label: { Image(systemName: "arrow.uturn.backward") }.accessibilityLabel("Deshacer")
                Button { control.rehacer() } label: { Image(systemName: "arrow.uturn.forward") }.accessibilityLabel("Rehacer")
                if esIPad { Spacer() }
                Button(role: .destructive) { confirmarLimpiar = true } label: { Image(systemName: "trash") }.accessibilityLabel("Limpiar la hoja")
            }
        }
        .confirmationDialog("¿Limpiar la hoja?", isPresented: $confirmarLimpiar, titleVisibility: .visible) {
            Button("Borrar todo lo escrito", role: .destructive) { control.limpiar() }
        }
        .confirmationDialog("¿Borrar la hoja?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
            Button("Borrar la hoja", role: .destructive) { almacen.borrar(hoja); cerrar() }
        }
        .onAppear { titulo = hoja.titulo }
        .onDisappear { control.guardarYa() }
    }

    private var compartir: some View {
        let h = HojaExportable(control: control, plantilla: hoja.plantilla)
        return Menu {
            ShareLink(item: h, preview: SharePreview(titulo, image: Image(systemName: "pencil.and.scribble"))) { Label("Como imagen", systemImage: "photo") }
            ShareLink(item: HojaExportablePDF(hoja: h), preview: SharePreview(titulo, image: Image(systemName: "doc.richtext"))) { Label("Como PDF", systemImage: "doc.richtext") }
            Divider()
            Button(role: .destructive) { confirmarBorrar = true } label: { Label("Borrar la hoja", systemImage: "trash") }
        } label: { Image(systemName: "square.and.arrow.up") }
        .accessibilityLabel("Compartir o borrar la hoja")
    }
}

// MARK: - Lienzo

enum HerramientaPiernera { case lapiz, marcador, borrador }

/// Lo que la barra de abajo le pide al lienzo (el `PKCanvasView` vive en UIKit).
@MainActor
final class ControlLienzo: ObservableObject {
    weak var lienzo: PKCanvasView?
    var guardar: (() -> Void)?
    var dibujo: PKDrawing { lienzo?.drawing ?? PKDrawing() }
    /// El ancho con el que se está escribiendo (el de la hoja en pantalla).
    var ancho: Double = 390

    func usar(_ h: HerramientaPiernera) {
        switch h {
        // Tinta negra: PencilKit la muestra blanca sobre el fondo oscuro (y negra al exportar).
        case .lapiz: lienzo?.tool = PKInkingTool(.pen, color: .black, width: 3)
        case .marcador: lienzo?.tool = PKInkingTool(.marker, color: UIColor(Tema.aviso), width: 14)
        case .borrador: lienzo?.tool = PKEraserTool(.bitmap)
        }
    }
    func deshacer() { lienzo?.undoManager?.undo() }
    func rehacer() { lienzo?.undoManager?.redo() }
    func limpiar() { lienzo?.drawing = PKDrawing(); guardar?() }
    func guardarYa() { guardar?() }
}

struct LienzoPiernera: UIViewRepresentable {
    let hoja: HojaPiernera
    let ancho: CGFloat
    let almacen: AlmacenPiernera
    let control: ControlLienzo
    /// En el iPad, la paleta de herramientas de PencilKit; en el iPhone, la barra propia.
    let conSelector: Bool

    func makeCoordinator() -> Coordinador { Coordinador(hoja: hoja, almacen: almacen, control: control) }

    func makeUIView(context: Context) -> UIView {
        let contenedor = UIView()
        let fondo = VistaFondo()
        fondo.plantilla = hoja.plantilla
        fondo.translatesAutoresizingMaskIntoConstraints = false
        let lienzo = PKCanvasView()
        lienzo.translatesAutoresizingMaskIntoConstraints = false
        lienzo.overrideUserInterfaceStyle = .dark
        lienzo.backgroundColor = .clear
        lienzo.isOpaque = false
        lienzo.drawingPolicy = .anyInput
        lienzo.isScrollEnabled = false
        lienzo.tool = PKInkingTool(.pen, color: .black, width: 3)
        lienzo.delegate = context.coordinator
        contenedor.addSubview(fondo)
        contenedor.addSubview(lienzo)
        NSLayoutConstraint.activate([
            fondo.topAnchor.constraint(equalTo: contenedor.topAnchor), fondo.bottomAnchor.constraint(equalTo: contenedor.bottomAnchor),
            fondo.leadingAnchor.constraint(equalTo: contenedor.leadingAnchor), fondo.trailingAnchor.constraint(equalTo: contenedor.trailingAnchor),
            lienzo.topAnchor.constraint(equalTo: contenedor.topAnchor), lienzo.bottomAnchor.constraint(equalTo: contenedor.bottomAnchor),
            lienzo.leadingAnchor.constraint(equalTo: contenedor.leadingAnchor), lienzo.trailingAnchor.constraint(equalTo: contenedor.trailingAnchor),
        ])
        // Lo escrito antes, escalado si la hoja se escribió con otro ancho.
        var dib = almacen.dibujo(hoja)
        if hoja.ancho > 0, abs(hoja.ancho - Double(ancho)) > 1 {
            let s = Double(ancho) / hoja.ancho
            dib = dib.transformed(using: CGAffineTransform(scaleX: s, y: s))
        }
        lienzo.drawing = dib
        context.coordinator.lienzo = lienzo
        context.coordinator.ancho = Double(ancho)
        control.ancho = Double(ancho)
        control.lienzo = lienzo
        control.guardar = { [weak coord = context.coordinator] in coord?.guardarYa() }
        if conSelector {
            let selector = PKToolPicker()
            selector.addObserver(lienzo)
            selector.setVisible(true, forFirstResponder: lienzo)
            context.coordinator.selector = selector
            DispatchQueue.main.async { lienzo.becomeFirstResponder() }
        }
        return contenedor
    }

    func updateUIView(_ vista: UIView, context: Context) {
        context.coordinator.ancho = Double(ancho)
    }

    @MainActor
    final class Coordinador: NSObject, PKCanvasViewDelegate {
        let hoja: HojaPiernera
        let almacen: AlmacenPiernera
        let control: ControlLienzo
        weak var lienzo: PKCanvasView?
        var selector: PKToolPicker?
        var ancho: Double = 0
        private var pendiente: DispatchWorkItem?

        init(hoja: HojaPiernera, almacen: AlmacenPiernera, control: ControlLienzo) {
            self.hoja = hoja; self.almacen = almacen; self.control = control
        }

        /// Guarda a los 0,8 s de dejar de escribir.
        nonisolated func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            Task { @MainActor in self.programarGuardado() }
        }

        private func programarGuardado() {
            pendiente?.cancel()
            let w = DispatchWorkItem { [weak self] in
                Task { @MainActor in self?.guardarYa() }
            }
            pendiente = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
        }

        func guardarYa() {
            pendiente?.cancel()
            guard let lienzo else { return }
            almacen.guardar(hoja.id, dibujo: lienzo.drawing, ancho: ancho)
        }
    }
}
