import SwiftUI

/// Los colores de la marca (`apps/web/src/app/globals.css`) sobre los patrones de iOS: tarjetas,
/// letra del sistema con números redondeados y SF Symbols. Vector es sólo oscuro.
enum Tema {
    static let noche = Color(red: 0x0B / 255, green: 0x0D / 255, blue: 0x10 / 255)
    static let tarjeta = Color(red: 0x16 / 255, green: 0x19 / 255, blue: 0x1E / 255)
    static let tarjetaAlta = Color(red: 0x1E / 255, green: 0x22 / 255, blue: 0x29 / 255)
    static let cian = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)
    static let borde = Color.white.opacity(0.06)
    static let ok = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let aviso = Color(red: 0.98, green: 0.75, blue: 0.14)
    static let mal = Color(red: 0.97, green: 0.44, blue: 0.44)

    /// Números grandes: redondeados y de ancho fijo, para que no bailen al actualizarse.
    static func numero(_ tam: CGFloat, _ peso: Font.Weight = .bold) -> Font {
        .system(size: tam, weight: peso, design: .rounded).monospacedDigit()
    }

    static func color(_ t: Tono) -> Color {
        switch t {
        case .ok: return ok
        case .aviso: return aviso
        case .mal: return mal
        case .neutro: return .secondary
        }
    }
    static func icono(_ t: Tono) -> String {
        switch t {
        case .ok: return "checkmark.circle.fill"
        case .aviso: return "exclamationmark.triangle.fill"
        case .mal: return "xmark.octagon.fill"
        case .neutro: return "circle.dashed"
        }
    }
}

/// La tarjeta de la app: el fondo un escalón más claro que la noche, esquinas continuas.
struct Tarjeta<Contenido: View>: View {
    var titulo: String? = nil
    var icono: String? = nil
    var relleno: CGFloat = 18
    @ViewBuilder var contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let titulo {
                Label {
                    Text(titulo)
                } icon: {
                    if let icono { Image(systemName: icono).foregroundStyle(Tema.cian) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            }
            contenido
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(relleno)
        .background(Tema.tarjeta, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Tema.borde))
    }
}

/// El cuadradito de color con el símbolo del tipo de vuelo.
struct IconoVuelo: View {
    let tipo: String
    var body: some View {
        let (simbolo, color): (String, Color) = switch tipo {
        case "TRV": ("airplane", Tema.cian)
        case "SIM": ("desktopcomputer", .purple)
        default: ("arrow.trianglehead.2.clockwise", Tema.ok)
        }
        Image(systemName: simbolo)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Un vuelo en una fila: el ícono, la ruta, la fecha y el avión, y las horas.
struct FilaDeVuelo: View {
    let tipo: String
    let ruta: String
    let detalle: String
    let horas: String
    var body: some View {
        HStack(spacing: 12) {
            IconoVuelo(tipo: tipo)
            VStack(alignment: .leading, spacing: 2) {
                Text(ruta).font(.body.weight(.semibold)).lineLimit(1)
                Text(detalle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(horas).font(Tema.numero(17, .semibold))
                Text("h").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

enum Formato {
    private static func numero(_ min: Int, _ max: Int) -> NumberFormatter {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.numberStyle = .decimal
        f.minimumFractionDigits = min
        f.maximumFractionDigits = max
        return f
    }
    /// 1234.5 → "1.234,5"
    static func horas(_ h: Double, decimales: Int = 1) -> String {
        numero(decimales, decimales).string(from: NSNumber(value: h)) ?? String(h)
    }
    static func entero(_ n: Int) -> String {
        numero(0, 0).string(from: NSNumber(value: n)) ?? String(n)
    }
    /// "hace 20 minutos", en castellano y sin segundos.
    static func hace(_ d: Date, ahora: Date = .now) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.unitsStyle = .full
        let s = ahora.timeIntervalSince(d)
        return s < 60 ? "recién" : f.localizedString(for: d, relativeTo: ahora)
    }
    /// Una fecha ISO de la web, con o sin milisegundos.
    static func iso(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}
