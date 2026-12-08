import PencilKit
import PhotosUI
import SwiftUI

/// Piezas que comparten el Hangar y las firmas del libro.

/// Una fecha del libro (`AAAA-MM-DD`) para un `DatePicker` y de vuelta, en el calendario del
/// teléfono y al mediodía: así nunca se corre de día por la zona horaria. Lo que se muestra
/// escrito ("10 may 2027") lo manda la web.
enum FechaDelLibro {
    static func fecha(_ iso: String?) -> Date? {
        guard let iso, iso.count >= 10 else { return nil }
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
    static func iso(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Un número opcional en una fila de formulario ("TAS de crucero · 95 kt"), con coma decimal.
struct CampoNumeroHangar: View {
    let titulo: String
    @Binding var valor: Double?
    var unidad: String? = nil
    var entero = false

    var body: some View {
        HStack {
            Text(titulo)
            Spacer()
            TextField("—", value: $valor, format: .number.precision(.fractionLength(0...(entero ? 0 : 1))))
                .multilineTextAlignment(.trailing)
                .keyboardType(entero ? .numberPad : .decimalPad)
                .font(Tema.mono(16))
                .frame(maxWidth: 120)
            if let unidad { Text(unidad).font(Tema.mono(13)).foregroundStyle(.secondary) }
        }
    }
}

/// Lo mismo con un número que no es opcional (las horas de antes: vacío es cero).
struct CampoHoras: View {
    let titulo: String
    @Binding var valor: Double
    var entero = false

    var body: some View {
        CampoNumeroHangar(titulo: titulo, valor: Binding(get: { valor == 0 ? nil : valor }, set: { valor = max(0, $0 ?? 0) }), unidad: entero ? nil : "h", entero: entero)
    }
}

/// Una firma (PNG transparente con tinta azul o negra) sobre papel: en el fondo oscuro de la app
/// no se vería, y así se ve como va a quedar impresa.
struct PapelDeFirma: View {
    let png: String
    var alto: CGFloat = 80
    @State private var imagen: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white)
            if let imagen {
                Image(uiImage: imagen).resizable().scaledToFit().padding(8)
            } else {
                ProgressView().tint(.gray)
            }
        }
        .frame(height: alto)
        .task(id: png.count) { imagen = ImagenDeFirma.desde(png) }
        .accessibilityLabel("Imagen de la firma")
    }
}

/// Una banda de borde a borde (como `AvionesIncompletos` de la web), en mono chica.
struct BandaAviso: View {
    let texto: String
    var color: Color = Tema.cian
    var body: some View {
        Text(texto.uppercased(with: Locale(identifier: "es_AR")))
            .font(Tema.mono(11))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .background(color.opacity(0.05))
            .overlay(alignment: .top) { Rectangle().fill(color.opacity(0.3)).frame(height: 0.5) }
            .overlay(alignment: .bottom) { Rectangle().fill(color.opacity(0.3)).frame(height: 0.5) }
    }
}

/// Un botón de texto con ícono, como los de las pantallas de la app (sin caja).
struct BotonDeBloque: View {
    let titulo: String
    let icono: String
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            Label(titulo, systemImage: icono).font(.body.weight(.semibold))
        }
        .tint(Tema.cian)
        .padding(.top, 4)
    }
}

// MARK: - La foto de una firma

/// Sacar o elegir la foto de una firma y verla limpia. **La limpieza la hace la web**
/// (`/api/app/firmas/limpiar`, el mismo código que `CapturaFirma` en el navegador); la app sólo
/// achica la foto, la manda y muestra el PNG que vuelve. Los controles son los de la web: girar,
/// más o menos trazo, conservar los colores y el color de la tinta.
struct CapturaDeFirma: View {
    /// "firma" (el trazo solo) o "dorso" (la firma con sello: conserva colores).
    let modo: String
    @Binding var png: String?
    @EnvironmentObject var sesion: Sesion
    @State private var elegida: PhotosPickerItem?
    @State private var jpeg: Data?
    @State private var opciones: OpcionesLimpieza
    @State private var limpia: FirmaLimpia?
    @State private var limpiando = false
    @State private var error: String?
    @State private var camara = false

    init(modo: String, png: Binding<String?>) {
        self.modo = modo
        _png = png
        _opciones = State(initialValue: OpcionesLimpieza(modo: modo))
    }

    private var hayCamara: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if hayCamara {
                    Button { camara = true } label: { Label("Sacar foto", systemImage: "camera") }
                        .buttonStyle(.bordered)
                }
                PhotosPicker(selection: $elegida, matching: .images) {
                    Label(hayCamara ? "Galería" : "Elegir una foto", systemImage: "photo")
                }
                .buttonStyle(.bordered)
            }
            .tint(Tema.cian)

            Text(modo == "dorso"
                 ? "Fotografiá la firma con su sello o aclaración, sobre papel liso y con buena luz. El sello conserva su color."
                 : "Fotografiá la firma sobre papel liso, con buena luz y de cerca.")
                .font(.footnote).foregroundStyle(.secondary)

            if jpeg != nil {
                ZStack {
                    if let l = limpia { PapelDeFirma(png: l.png, alto: 120) } else {
                        RoundedRectangle(cornerRadius: 10).fill(Color.white).frame(height: 120)
                    }
                    if limpiando { ProgressView().tint(.gray) }
                }
                if let error { Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Tema.aviso) }
                controles
            }
            Text("La foto se limpia en el servidor de Vector, sin servicios de afuera, y no se guarda hasta que toques Guardar.")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .onChange(of: elegida) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { usar(img) } else { error = "No se pudo abrir esa foto." }
                elegida = nil
            }
        }
        .sheet(isPresented: $camara) {
            Camara { img in camara = false; if let img { usar(img) } }.ignoresSafeArea()
        }
        .task(id: TareaLimpieza(jpeg: jpeg?.count ?? 0, opciones: opciones)) {
            guard let jpeg else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            limpiando = true
            defer { limpiando = false }
            do {
                let l = try await sesion.limpiarFirma(jpeg, opciones)
                guard !Task.isCancelled else { return }
                limpia = l
                png = l.png
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                limpia = nil
                png = nil
                self.error = error.localizedDescription
            }
        }
    }

    private struct TareaLimpieza: Equatable { let jpeg: Int; let opciones: OpcionesLimpieza }

    private var controles: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Trazo").font(.subheadline)
                Slider(value: $opciones.ajuste, in: -1...1, step: 0.25) { Text("Trazo") } minimumValueLabel: {
                    Image(systemName: "minus")
                } maximumValueLabel: {
                    Image(systemName: "plus")
                }
            }
            Toggle("Conservar los colores", isOn: $opciones.colores).font(.subheadline)
            if !opciones.colores {
                Picker("Tinta", selection: $opciones.tinta) {
                    Text("Azul").tag("azul")
                    Text("Negra").tag("negro")
                }
                .pickerStyle(.segmented)
            }
            Button { opciones.giros = (opciones.giros + 1) % 4 } label: { Label("Girar", systemImage: "rotate.right") }
                .tint(Tema.cian)
        }
        .tint(Tema.cian)
    }

    private func usar(_ img: UIImage) {
        guard let d = ImagenDeFirma.paraMandar(img) else { error = "No se pudo leer esa foto."; return }
        opciones = OpcionesLimpieza(modo: modo)
        limpia = nil
        png = nil
        error = nil
        jpeg = d
    }
}

/// La cámara de iOS (PhotosPicker no saca fotos).
struct Camara: UIViewControllerRepresentable {
    let alTerminar: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinador { Coordinador(alTerminar) }

    final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let alTerminar: (UIImage?) -> Void
        init(_ f: @escaping (UIImage?) -> Void) { alTerminar = f }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            alTerminar(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { alTerminar(nil) }
    }
}

// MARK: - Dibujar tu firma

/// Tu firma de titular, dibujada con el dedo o el lápiz (como `FirmaPiloto` de la web): tinta azul
/// sobre blanco, recortada al trazo y en PNG transparente.
struct DibujoDeFirma: UIViewRepresentable {
    let lienzo: PKCanvasView

    /// El azul de la web (`#0b1f6b`).
    static let tinta = UIColor(red: 0x0B / 255, green: 0x1F / 255, blue: 0x6B / 255, alpha: 1)

    func makeUIView(context: Context) -> PKCanvasView {
        lienzo.drawingPolicy = .anyInput
        lienzo.tool = PKInkingTool(.pen, color: Self.tinta, width: 3)
        lienzo.backgroundColor = .white
        lienzo.isOpaque = true
        // En oscuro PencilKit invierte la tinta: el papel es claro.
        lienzo.overrideUserInterfaceStyle = .light
        return lienzo
    }
    func updateUIView(_ v: PKCanvasView, context: Context) {}

    /// El trazo recortado, con un margen, como data URL PNG (fondo transparente).
    static func png(de lienzo: PKCanvasView) -> String? {
        let dibujo = lienzo.drawing
        guard !dibujo.strokes.isEmpty else { return nil }
        let marco = dibujo.bounds.insetBy(dx: -8, dy: -8)
        var img: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            img = dibujo.image(from: marco, scale: 2)
        }
        return img.flatMap(ImagenDeFirma.dataURL)
    }
}
