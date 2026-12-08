import SwiftUI
import WidgetKit

/// Lo que comparten los widgets que leen la foto del inicio (`Instantanea`): colores de la marca, el rótulo
/// en mono, el pie con la hora de la foto y el proveedor. Ninguno pide nada a la red salvo el del clima.
enum W {
    static let noche = Color(red: 0x0B / 255, green: 0x0D / 255, blue: 0x10 / 255)
    static let cian = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)
    static let ok = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let aviso = Color(red: 0.98, green: 0.75, blue: 0.14)
    static let mal = Color(red: 0.97, green: 0.44, blue: 0.44)
    static let tenue = Color.white.opacity(0.55)

    static func color(_ tono: String) -> Color {
        switch tono {
        case "ok": return ok
        case "aviso": return aviso
        case "mal": return mal
        default: return tenue
        }
    }

    /// "1.234,5" para horas, "3" para lo que se cuenta (aterrizajes, vuelos).
    static func numero(_ v: Double, horas: Bool = true) -> String {
        horas ? Instantanea.horas(v) : String(Int(v.rounded()))
    }
}

/// "CAMINO A LA PCA": mono, mayúscula, cian, como el rótulo de las pantallas.
struct Rotulo: View {
    let texto: String
    var body: some View {
        Text(texto.uppercased())
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .kerning(0.8)
            .foregroundStyle(W.cian)
            .lineLimit(1)
    }
}

/// De cuándo es lo que se muestra: la foto es de la última vez que la app leyó el inicio.
struct PieFoto: View {
    let foto: Instantanea
    var body: some View {
        if foto.vieja {
            Label("Leído \(foto.deCuando)", systemImage: "clock.arrow.circlepath")
                .font(.system(size: 9))
                .foregroundStyle(W.aviso)
                .lineLimit(1)
        } else {
            Text(.currentDate, format: .reference(to: foto.leidaEn, allowedFields: [.day, .hour, .minute], maxFieldCount: 1))
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.4))
                .lineLimit(1)
        }
    }
}

/// Sin foto todavía: la app nunca leyó el inicio en este teléfono (o se cerró la sesión).
struct SinFoto: View {
    var texto = "Abrí Vector una vez para ver esto."
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "airplane").font(.title3).foregroundStyle(W.cian)
            Text(texto).font(.system(size: 12, weight: .medium)).foregroundStyle(W.tenue)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Una barra fina de avance, como las del tracker de la web.
struct Barra: View {
    let fraccion: Double
    var color: Color = W.cian
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(color).frame(width: max(3, g.size.width * min(1, max(0, fraccion))))
            }
        }
        .frame(height: 4)
    }
}

/// Un anillo de avance con el número adentro.
struct Anillo<Centro: View>: View {
    let fraccion: Double
    var color: Color = W.cian
    var grosor: CGFloat = 7
    @ViewBuilder var centro: Centro
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: grosor)
            Circle()
                .trim(from: 0, to: min(1, max(0.001, fraccion)))
                .stroke(color, style: StrokeStyle(lineWidth: grosor, lineCap: .round))
                .rotationEffect(.degrees(-90))
            centro
        }
    }
}

struct Entrada: TimelineEntry {
    let date: Date
    let foto: Instantanea?
}

/// El proveedor de todos los widgets de la foto. La app los recarga cada vez que lee el inicio; esto vuelve a
/// mirar cada 3 h y a la medianoche argentina, para que los días que faltan de un vencimiento cambien solos.
struct Proveedor: TimelineProvider {
    func placeholder(in context: Context) -> Entrada { Entrada(date: .now, foto: .ejemplo) }

    func getSnapshot(in context: Context, completion: @escaping (Entrada) -> Void) {
        // En la galería de widgets, si todavía no hay foto, se muestra el ejemplo (no son datos de nadie).
        let foto = Instantanea.leer()
        completion(Entrada(date: .now, foto: context.isPreview && foto == nil ? .ejemplo : foto))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entrada>) -> Void) {
        let ahora = Date.now
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")!
        let medianoche = cal.startOfDay(for: ahora.addingTimeInterval(86_400)).addingTimeInterval(60)
        let proxima = min(ahora.addingTimeInterval(3 * 3600), medianoche)
        completion(Timeline(entries: [Entrada(date: ahora, foto: Instantanea.leer())], policy: .after(proxima)))
    }
}

extension Instantanea {
    /// Para la galería de widgets y las vistas previas: inventado, no es la bitácora de nadie.
    static var ejemplo: Instantanea {
        var f = Instantanea(tono: "ok", puede: "Podés volar como piloto al mando.", seccion: "61.060", horasTotales: 168.7,
                            ultimos30: 4.2, vuelos: 80, queda: "Te faltan 31,3 h para la PCA", leidaEn: .now)
        f.licencia = FotoLicencia(meta: "PCA", seccion: "61.620", faltan: 31.3, requisitos: [
            FotoRequisito(clave: "total", label: "Experiencia total", actual: 168.7, objetivo: 200, esHoras: true),
            FotoRequisito(clave: "pic", label: "PIC", actual: 92.4, objetivo: 100, esHoras: true),
            FotoRequisito(clave: "picTravesia", label: "PIC Travesía", actual: 14.5, objetivo: 20, esHoras: true),
            FotoRequisito(clave: "nocturno", label: "PIC Nocturno", actual: 5, objetivo: 5, esHoras: true),
            FotoRequisito(clave: "aterrizajesNocturnos", label: "Aterrizajes Noct.", actual: 8, objetivo: 10, esHoras: false),
        ])
        let hoy = Date.now
        let iso = { (dias: Double) -> String in
            let fm = DateFormatter()
            fm.locale = Locale(identifier: "en_US_POSIX")
            fm.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
            fm.dateFormat = "yyyy-MM-dd"
            return fm.string(from: hoy.addingTimeInterval(dias * 86_400))
        }
        f.vencimientos = [
            FotoVencimiento(etiqueta: "Experiencia reciente", valor: "Al día", tono: "ok", vence: nil),
            FotoVencimiento(etiqueta: "CMA", valor: "", tono: "aviso", vence: iso(24)),
            FotoVencimiento(etiqueta: "Licencia", valor: "", tono: "ok", vence: iso(310)),
        ]
        f.pack = FotoPack(modo: "pack", restan: 6.5, total: 10, detalle: "Pack 10 h", alcanza: "12 feb", poco: false,
                          saldoTexto: nil, alcanzaHoras: nil, mes: nil)
        f.vuelosRecientes = [
            FotoVuelo(id: "1", tipo: "TRV", fecha: "06 DIC", ruta: "SADF → SAAR", matricula: "LV-ABC", horas: "1,8"),
            FotoVuelo(id: "2", tipo: "LOC", fecha: "02 DIC", ruta: "SADF", matricula: "LV-ABC", horas: "0,9"),
            FotoVuelo(id: "3", tipo: "TRV", fecha: "28 NOV", ruta: "SAAR → SADF", matricula: "LV-XYZ", horas: "1,6"),
        ]
        f.aerodromo = "SADF"
        return f
    }
}
