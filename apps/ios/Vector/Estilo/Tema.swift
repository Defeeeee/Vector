import SwiftUI

/// Los colores y las letras de la marca (`apps/web/src/app/globals.css`). Vector es sólo oscuro.
enum Tema {
    static let noche = Color(red: 0x0B / 255, green: 0x0D / 255, blue: 0x10 / 255)
    static let carbon = Color(red: 0x16 / 255, green: 0x19 / 255, blue: 0x1E / 255)
    static let cabina = Color(red: 0x0F / 255, green: 0x1B / 255, blue: 0x2D / 255)
    static let cian = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)
    static let linea = Color.white.opacity(0.08)
    static let texto = Color.white
    static let tenue = Color(red: 0.63, green: 0.66, blue: 0.71)
    static let apagado = Color(red: 0.44, green: 0.47, blue: 0.52)
    static let ok = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let aviso = Color(red: 0.98, green: 0.75, blue: 0.14)
    static let mal = Color(red: 0.97, green: 0.44, blue: 0.44)

    /// Plus Jakarta Sans (variable): títulos y texto.
    static func display(_ tam: CGFloat, _ peso: Font.Weight = .bold) -> Font {
        .custom("Plus Jakarta Sans", size: tam).weight(peso)
    }
    /// IBM Plex Mono: rótulos, números y datos.
    static func mono(_ tam: CGFloat, fuerte: Bool = false) -> Font {
        .custom(fuerte ? "IBMPlexMono-SemiBold" : "IBMPlexMono-Regular", size: tam)
    }
}

/// El rótulo en mono con el punto cian, como `PageHeader` de la web.
struct Rotulo: View {
    let texto: String
    var punto = false
    var body: some View {
        HStack(spacing: 8) {
            if punto { Circle().fill(Tema.cian).frame(width: 6, height: 6) }
            Text(texto.uppercased())
                .font(Tema.mono(11, fuerte: true))
                .tracking(1.6)
                .foregroundStyle(Tema.apagado)
        }
    }
}

/// Un bloque separado por la línea fina de arriba (sin cajas: Federico, "sin bento").
struct Bloque<Contenido: View>: View {
    let titulo: String?
    @ViewBuilder var contenido: Contenido
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let titulo { Rotulo(texto: titulo) }
            contenido
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 22)
        .overlay(alignment: .top) { Rectangle().fill(Tema.linea).frame(height: 1) }
    }
}

enum Formato {
    /// 1234.5 → "1.234,5"
    static func horas(_ h: Double, decimales: Int = 1) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.minimumFractionDigits = decimales
        f.maximumFractionDigits = decimales
        return f.string(from: NSNumber(value: h)) ?? String(h)
    }
    static func entero(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_AR")
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }
}
