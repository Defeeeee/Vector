import AppIntents
import SwiftUI
import WidgetKit

/// El METAR de un aeródromo, leído para el piloto: categoría, viento, visibilidad, techo, QNH y temperatura.
/// Es el único widget que va a la red: le pide el METAR a aviationweather.gov (como la ficha de Aeródromos
/// de la web) sin token ni datos tuyos, sólo el indicador. La categoría es la de aviationweather.gov, no los
/// mínimos de la RAAC 91. Lo que no entiende no lo inventa: queda «—» y el texto crudo se muestra en el mediano.
struct ClimaAerodromo: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ClimaAerodromo", intent: ElegirAerodromo.self, provider: ProveedorClima()) { e in
            VistaClima(e: e)
                .containerBackground(for: .widget) { W.noche }
                .widgetURL(URL(string: e.oaci.map { "vector://aerodromo/\($0)" } ?? "vector://inicio"))
        }
        .configurationDisplayName("Clima del aeródromo")
        .description("El METAR de tu aeródromo, en palabras: viento, visibilidad, techo y QNH. Por defecto, de donde más salís.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct ElegirAerodromo: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Aeródromo"
    static let description = IntentDescription("El aeródromo del que querés ver el METAR.")

    @Parameter(title: "Indicador OACI", description: "Por ejemplo SADF. Vacío: el aeródromo de donde más salís.")
    var oaci: String?
}

struct EntradaClima: TimelineEntry {
    let date: Date
    /// El indicador pedido, o `nil` si no hay ninguno (sin elegir y sin vuelos).
    let oaci: String?
    let metar: Metar?
    /// Si no se pudo leer ahora y se muestra lo último guardado.
    let guardado: Bool
}

/// Lo que se usa del METAR. Viento, visibilidad y QNH salen del texto crudo (como `clima-piloto.ts`);
/// la categoría, la temperatura y las nubes, del JSON de aviationweather.gov.
struct Metar: Codable, Equatable {
    var oaci: String
    var nombre: String?
    var crudo: String
    var hora: Date?
    var categoria: String?
    var tempC: Double?
    var rocioC: Double?
    var viento: String?
    var visibilidad: String?
    var techo: String?
    var qnh: Int?

    var colorCategoria: Color {
        switch categoria {
        case "VFR": return W.ok
        case "MVFR": return W.cian
        case "IFR": return W.mal
        case "LIFR": return Color(red: 0.85, green: 0.45, blue: 0.95)
        default: return W.tenue
        }
    }

    /// Del JSON de `api/data/metar?format=json`. `nil` si no trae el texto crudo.
    init?(json: [String: Any]) {
        guard let crudo = json["rawOb"] as? String, let oaci = json["icaoId"] as? String else { return nil }
        self.oaci = oaci
        self.crudo = crudo
        nombre = (json["name"] as? String)?.components(separatedBy: ",").first
        hora = (json["obsTime"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? (json["obsTime"] as? Int).map { Date(timeIntervalSince1970: Double($0)) }
        let cat = (json["fltCat"] as? String) ?? (json["fltcat"] as? String)
        categoria = ["VFR", "MVFR", "IFR", "LIFR"].contains(cat ?? "") ? cat : nil
        tempC = json["temp"] as? Double
        rocioC = json["dewp"] as? Double
        let p = Metar.leer(crudo)
        viento = p.viento
        visibilidad = p.visibilidad
        qnh = p.qnh
        techo = p.techo
    }

    /// Los grupos del texto crudo que se entienden; lo demás se ignora.
    static func leer(_ crudo: String) -> (viento: String?, visibilidad: String?, qnh: Int?, techo: String?) {
        var viento: String?, vis: String?, qnh: Int?, techo: String?
        var cavok = false, sinNubes = false
        let grupos = crudo.split(separator: " ").map(String.init)
        for g in grupos {
            if viento == nil, let r = g.range(of: #"^(\d{3}|VRB)(\d{2,3})(G(\d{2,3}))?KT$"#, options: .regularExpression), r.lowerBound == g.startIndex {
                let dir = String(g.prefix(3))
                let resto = g.dropFirst(3).dropLast(2)
                let partes = resto.split(separator: "G")
                let kt = Int(partes.first ?? "") ?? 0
                if kt == 0 { viento = "Calma" }
                else {
                    var t = dir == "VRB" ? "Variable \(kt) kt" : "\(dir)° \(kt) kt"
                    if partes.count > 1, let r = Int(partes[1]) { t += ", ráfagas \(r)" }
                    viento = t
                }
            } else if g == "CAVOK" {
                cavok = true
                vis = "10 km o más"
            } else if vis == nil, g.count == 4, g.allSatisfy(\.isNumber), let m = Int(g), grupos.firstIndex(of: g) ?? 0 > 1 {
                vis = m >= 9999 ? "10 km o más" : m >= 5000 ? "\(m / 1000) km" : "\(m) m"
            } else if qnh == nil, g.hasPrefix("Q"), g.count == 5, let q = Int(g.dropFirst()) {
                qnh = q
            } else if ["NSC", "SKC", "CLR", "NCD"].contains(g) {
                sinNubes = true
            } else if techo == nil, let pre = ["BKN", "OVC", "VV"].first(where: { g.hasPrefix($0) }) {
                let n = g.dropFirst(pre.count).prefix(3)
                if n.count == 3, let c = Int(n) { techo = "\((c * 100).formatted(.number.locale(Locale(identifier: "es_AR")))) ft" }
            }
        }
        if techo == nil, cavok || sinNubes || grupos.contains(where: { $0.hasPrefix("FEW") || $0.hasPrefix("SCT") }) { techo = "Sin techo" }
        return (viento, vis, qnh, techo)
    }
}

struct ProveedorClima: AppIntentTimelineProvider {
    private static let ejemplo = Metar(json: [
        "icaoId": "SADF", "name": "San Fernando", "rawOb": "METAR SADF 081500Z 27008KT 9999 FEW030 28/12 Q1015",
        "obsTime": Date.now.timeIntervalSince1970 - 1200, "fltCat": "VFR", "temp": 28.0, "dewp": 12.0,
    ])

    func placeholder(in context: Context) -> EntradaClima {
        EntradaClima(date: .now, oaci: "SADF", metar: Self.ejemplo, guardado: false)
    }

    func snapshot(for configuration: ElegirAerodromo, in context: Context) async -> EntradaClima {
        if context.isPreview && Instantanea.leer() == nil { return placeholder(in: context) }
        return await entrada(configuration)
    }

    func timeline(for configuration: ElegirAerodromo, in context: Context) async -> Timeline<EntradaClima> {
        // Los METAR salen cada hora (y algún SPECI): cada 30 min alcanza y cuida el presupuesto de recargas.
        Timeline(entries: [await entrada(configuration)], policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    private func entrada(_ c: ElegirAerodromo) async -> EntradaClima {
        let elegido = c.oaci?.trimmingCharacters(in: .whitespaces).uppercased()
        let oaci = (elegido?.isEmpty == false ? elegido : nil) ?? Instantanea.leer()?.aerodromo
        guard let oaci, oaci.count == 4, oaci.allSatisfy({ $0.isLetter && $0.isASCII }) else {
            return EntradaClima(date: .now, oaci: nil, metar: nil, guardado: false)
        }
        if let m = await Self.pedir(oaci) {
            Self.guardar(m)
            return EntradaClima(date: .now, oaci: oaci, metar: m, guardado: false)
        }
        return EntradaClima(date: .now, oaci: oaci, metar: Self.ultimo(oaci), guardado: true)
    }

    static func pedir(_ oaci: String) async -> Metar? {
        guard let url = URL(string: "https://aviationweather.gov/api/data/metar?ids=\(oaci)&format=json") else { return nil }
        var pedido = URLRequest(url: url, timeoutInterval: 15)
        pedido.setValue("Vector (widget de iOS)", forHTTPHeaderField: "User-Agent")
        guard let (datos, resp) = try? await URLSession.shared.data(for: pedido),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let lista = try? JSONSerialization.jsonObject(with: datos) as? [[String: Any]],
              let primero = lista.first else { return nil }
        return Metar(json: primero)
    }

    // Lo último que se leyó de cada aeródromo, para mostrarlo (diciendo de cuándo es) si la red falla.
    private static func clave(_ oaci: String) -> String { "metar-\(oaci)" }
    static func guardar(_ m: Metar) {
        if let d = try? JSONEncoder().encode(m) { UserDefaults.standard.set(d, forKey: clave(m.oaci)) }
    }
    static func ultimo(_ oaci: String) -> Metar? {
        UserDefaults.standard.data(forKey: clave(oaci)).flatMap { try? JSONDecoder().decode(Metar.self, from: $0) }
    }
}

struct VistaClima: View {
    @Environment(\.widgetFamily) private var familia
    let e: EntradaClima

    var body: some View {
        if let m = e.metar {
            switch familia {
            case .accessoryInline:
                Text("\(m.oaci) \(m.categoria ?? "") \(m.viento ?? "")")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(m.oaci) \(m.categoria ?? "METAR")").font(.caption.weight(.semibold)).widgetAccentable()
                    Text(m.viento ?? "Viento —").font(.caption2)
                    Text([m.visibilidad, m.qnh.map { "Q\($0)" }].compactMap { $0 }.joined(separator: " · ")).font(.caption2)
                }
            case .systemMedium:
                VStack(alignment: .leading, spacing: 8) {
                    cabecera(m)
                    HStack(alignment: .top, spacing: 12) {
                        dato("Viento", m.viento)
                        dato("Visibilidad", m.visibilidad)
                        dato("Techo", m.techo)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        dato("QNH", m.qnh.map { "\($0) hPa" })
                        dato("Temp / rocío", m.tempC.map { t in "\(Int(t.rounded()))° / \(m.rocioC.map { "\(Int($0.rounded()))°" } ?? "—")" })
                        Spacer().frame(maxWidth: .infinity)
                    }
                    Spacer(minLength: 0)
                    Text(m.crudo).font(.system(size: 8, design: .monospaced)).foregroundStyle(W.tenue).lineLimit(2)
                }
                .foregroundStyle(.white)
            default:
                VStack(alignment: .leading, spacing: 5) {
                    cabecera(m)
                    dato("Viento", m.viento)
                    dato("Visibilidad", m.visibilidad)
                    dato("QNH", m.qnh.map { "\($0) hPa" })
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
            }
        } else if e.oaci == nil {
            if familia.esAccesorio { Text("Elegí el aeródromo") } else {
                SinFoto(texto: "Mantené apretado el widget y tocá Editar para elegir el aeródromo.")
            }
        } else {
            if familia.esAccesorio { Text("\(e.oaci!) sin METAR") } else {
                VStack(alignment: .leading, spacing: 6) {
                    Rotulo(texto: e.oaci!)
                    Text("No pude leer el METAR ahora.").font(.system(size: 12, weight: .medium)).foregroundStyle(W.tenue)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func cabecera(_ m: Metar) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text(m.oaci).font(.system(size: 15, weight: .bold, design: .monospaced))
            if let c = m.categoria {
                Text(c).font(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(m.colorCategoria.opacity(0.2)))
                    .foregroundStyle(m.colorCategoria)
            }
            Spacer(minLength: 2)
            if let h = m.hora {
                Text(.currentDate, format: .reference(to: h, allowedFields: [.day, .hour, .minute], maxFieldCount: 1)).font(.system(size: 9)).foregroundStyle(e.guardado ? W.aviso : W.tenue).lineLimit(1)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private func dato(_ rotulo: String, _ valor: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(rotulo.uppercased()).font(.system(size: 8, weight: .semibold, design: .monospaced)).foregroundStyle(W.cian)
            Text(valor ?? "—").font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
