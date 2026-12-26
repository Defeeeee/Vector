import SwiftUI

/// «Plan» (0.14): cuándo salís, si salís, a qué altitud, con qué alternativa y qué hay en cada aeródromo. Las
/// cuentas son de la web (`/api/app/preparar`); lo que muestra esto es qué está bien y qué mirar. **La decisión
/// es del piloto**, y lo que no se pudo leer se dice (invariante 2).
struct PlanDeLaRuta: View {
    let avion: Avion?
    let abrir: (MapaView.Hoja) -> Void
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var prep = Preparacion.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @State private var presentando = false
    @State private var errorAlPresentar: String?

    /// Sin hora elegida, la del plan que se está mostrando: si no, la salida se correría y la llegada no.
    private var salida: Date {
        let e = prep.entrada(activa)
        return !e.elegida && prep.vigente(e) != nil ? prep.para?.salida ?? e.salida : e.salida
    }

    var body: some View {
        if activa.puntos.count < 2 {
            Text("Armá la ruta con al menos dos puntos y acá vas a ver la hora, el viento, el combustible, el clima y los NOTAM.")
                .font(.subheadline).foregroundStyle(.secondary).padding(18).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let e = prep.entrada(activa)
            let vigente = prep.vigente(e)
            VStack(alignment: .leading, spacing: 0) {
                hora(vigente)
                if let p = vigente {
                    if let c = p.calculadoEn, Date.now.timeIntervalSince(c) > 20 * 60 {
                        BandaDeVuelo(icono: "clock.arrow.circlepath", texto: "Calculado \(Formato.hace(c)): el clima y los NOTAM pueden haber cambiado.", color: Tema.aviso)
                    }
                    salgo(p)
                    altitudes(p)
                } else if prep.calculando || prep.error == nil {
                    HStack(spacing: 10) { ProgressView(); Text("Leyendo el viento, el clima y los NOTAM…").font(.subheadline).foregroundStyle(.secondary) }
                        .padding(18)
                }
                if vigente == nil || !prep.calculando, let error = prep.error {
                    HStack {
                        Label(error, systemImage: "wifi.slash").font(.footnote).foregroundStyle(Tema.aviso)
                        Spacer()
                        Button("Reintentar") { Task { await prep.calcular(e, sesion: sesion) } }.font(.footnote.weight(.semibold)).foregroundStyle(Tema.cian)
                    }
                    .buttonStyle(.plain).padding(18)
                }
                conQuien
                minimos
                TodoGuardado(plan: vigente)
                presentar(vigente)
                EscuelaDelPlan(abrir: abrir)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: la hora

    private func hora(_ p: Preparado?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SALE").font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
                    DatePicker("Hora de salida", selection: Binding(get: { salida }, set: { activa.salida = $0 }), in: Date.now.addingTimeInterval(-HoraDeSalida.tolerancia)...Date.now.addingTimeInterval(5 * 86400))
                        .labelsHidden().datePickerStyle(.compact).tint(Tema.cian)
                        .environment(\.timeZone, TimeZone(identifier: "America/Argentina/Buenos_Aires")!)
                        .environment(\.locale, Locale(identifier: "es_AR@hours=h23"))
                }
                Spacer(minLength: 8)
                correr("−15", "Salir 15 minutos antes", -15)
                correr("+15", "Salir 15 minutos después", 15)
            }
            HStack(spacing: 18) {
                dato("LLEGA", p?.llegadaEn.map(Hora.argentina) ?? "—")
                dato("EN RUTA", p?.minutos.map(ResumenDeRuta.reloj) ?? "—")
                dato("SE PONE EL SOL", p?.sol?.puesta ?? "—")
                Spacer(minLength: 0)
                if prep.calculando, p != nil { ProgressView().controlSize(.small) }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }

    private func dato(_ r: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(r).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary)
            Text(v).font(Tema.numero(20))
        }
        .accessibilityElement(children: .combine)
    }

    private func correr(_ t: String, _ nombre: String, _ min: Double) -> some View {
        Button { activa.salida = HoraDeSalida.correr(salida, minutos: min, ahora: .now) } label: {
            Text(t).font(Tema.mono(15, .semibold)).foregroundStyle(Tema.cian).frame(width: 52, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(nombre)
    }

    // MARK: ¿Salgo?

    private func salgo(_ p: Preparado) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Encabezado("¿Salgo?")
            Text(Self.resumen(p.items)).font(Tema.display(21)).padding(.horizontal, 18).padding(.bottom, 8)
            ForEach(p.items.filter { $0.codigo == nil }, id: \.self) { i in
                Renglon(estado: i.estado, titulo: i.titulo, detalle: i.detalle) {
                    if i.clave == "combustible", let a = avion {
                        CampoNumero(valor: Binding(get: { prep.litros[a.id] ?? 0 }, set: { prep.litros[a.id] = $0 }), unidad: "L").fixedSize().padding(.leading, 4).padding(.trailing, 12).frame(height: 40)
                            .overlay { Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1) }.accessibilityLabel("Litros a bordo")
                    } else if i.clave == "peso", let a = avion {
                        Button { abrir(.peso(a.id, p.combustible?.vueloL)) } label: { Text("Cargar").font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian).frame(minHeight: 44) }.buttonStyle(.plain)
                    }
                }
            }
            alternativa(p)
            ForEach(p.aerodromos) { a in AerodromoDelPlan(a: a, abrirFicha: { abrir(.ficha(a.codigo)) }) }
            Text("Vector te muestra lo que encontró. Salir o no lo decidís vos.").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 12)
        }
    }

    static func resumen(_ i: [Preparado.Item]) -> String {
        let mal = i.filter { $0.estado == .mal }.count, mirar = i.filter { $0.estado == .mirar }.count, no = i.filter { $0.estado == .nose }.count
        let partes = [mal > 0 ? "\(mal) en contra" : nil, mirar > 0 ? "\(mirar) para mirar" : nil, no > 0 ? "\(no) sin saber" : nil].compactMap { $0 }
        return partes.isEmpty ? "Nada en contra" : partes.joined(separator: " · ")
    }

    private func alternativa(_ p: Preparado) -> some View {
        let destino = activa.puntos.last!
        let cerca = Ruta.cercanos(destino.punto, datos.datos?.aerodromos ?? [], 12).filter { $0.aerodromo.codigo != destino.codigo && $0.aerodromo.codigo.count == 4 && $0.distanciaNm > 1 }
        return HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.branch").foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text("Alternativa").font(.subheadline.weight(.semibold))
                Text(p.alternativaNm.map { "A \(Int($0.rounded())) NM de \(Planilla.nombreCorto(destino))" } ?? "Suma su combustible y su clima al plan.").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Menu {
                Picker("Alternativa", selection: $activa.alternativa) {
                    Text("Sin alternativa").tag(String?.none)
                    if let a = activa.alternativa, !cerca.contains(where: { $0.aerodromo.codigo == a }) { Text(a).tag(Optional(a)) }
                    ForEach(cerca) { c in Text("\(c.aerodromo.codigo) · \(c.aerodromo.nombre) · \(Int(c.distanciaNm.rounded())) NM").tag(Optional(c.aerodromo.codigo)) }
                }
            } label: {
                HStack(spacing: 5) { Text(activa.alternativa ?? "Elegir"); Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)) }
                    .font(Tema.mono(15, .semibold)).foregroundStyle(Tema.cian).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 6)
        .overlay(alignment: .top) { Raya() }
    }

    // MARK: la altitud

    @ViewBuilder private func altitudes(_ p: Preparado) -> some View {
        if let todas = p.altitudes, !todas.isEmpty {
            let mejor = todas.first { $0.mejor }, esta = todas.first { $0.altitudFt == activa.altitudFt }
            Plegable(titulo: "Altitud según el viento", detalle: Self.queConviene(esta, mejor)) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(["ALTITUD", "VIENTO", "GS", "TIEMPO", "LITROS"], id: \.self) { t in
                            Text(t).font(Tema.mono(10, .semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: t == "ALTITUD" ? .leading : .trailing)
                        }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 6)
                    ForEach(todas, id: \.altitudFt) { a in fila(a) }
                    Text("El tiempo incluye el ascenso. El viento es el pronóstico de Open-Meteo para la hora en que pasás. «Baja» es a menos de 1.000 ft del terreno más alto." + (todas.contains { $0.vfr == true } ? " En cian, las que cumplen la tabla VFR por derrota (RAAC 91.159)." : ""))
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 10)
                }
            }
        } else if let m = p.sinAltitudes {
            Plegable(titulo: "Altitud según el viento", detalle: m) { EmptyView() }
        }
    }

    static func queConviene(_ esta: Preparado.Altitud?, _ mejor: Preparado.Altitud?) -> String {
        guard let mejor, let m = mejor.minutos else { return "Tocá para comparar" }
        let ft = "\(Formato.entero(Int(mejor.altitudFt))) ft"
        guard let e = esta?.minutos else { return "La más rápida: \(ft)" }
        let dif = Int((e - m).rounded())
        return dif < 2 ? "La que elegiste está bien: ninguna ahorra más de un minuto" : "A \(ft) son \(dif) minutos menos"
    }

    private func fila(_ a: Preparado.Altitud) -> some View {
        let puesta = a.altitudFt == activa.altitudFt
        return Button { activa.altitudFt = a.altitudFt } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Text(Formato.entero(Int(a.altitudFt))).foregroundStyle(puesta ? Tema.magenta : a.vfr == true ? Tema.cian : .white)
                        if a.mejor { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(Tema.ok).accessibilityLabel("La más rápida") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(a.colaKt.map { $0 >= 0.5 ? "+\(Int($0.rounded()))" : $0 <= -0.5 ? "−\(Int(abs($0).rounded()))" : "0" } ?? "—").foregroundStyle((a.colaKt ?? 0) >= 0 ? Tema.ok : Tema.aviso).frame(maxWidth: .infinity, alignment: .trailing)
                    Text(a.gsKt.map { "\(Int($0.rounded()))" } ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
                    Text(a.minutos.map(ResumenDeRuta.reloj) ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
                    Text(a.litros.map { "\(Int($0.rounded(.up)))" } ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(Tema.mono(15, .semibold))
                if a.baja || a.motivo != nil {
                    Text([a.baja ? "Baja para el terreno" : nil, a.motivo].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Tema.aviso)
                }
            }
            .padding(.horizontal, 18).frame(minHeight: 40)
            .background(puesta ? Tema.magenta.opacity(0.12) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(puesta ? .isSelected : [])
    }

    // MARK: con quién hablás

    @ViewBuilder private var conQuien: some View {
        if let d = datos.datos {
            let c = Frecuencias.deRuta(activa.puntos, altitudFt: activa.altitudFt, d)
            Plegable(titulo: "Con quién hablás", detalle: c.isEmpty ? "Sin dependencias en la ruta" : c.prefix(4).map { $0.dependencia.distintivo.capitalized(with: Locale(identifier: "es_AR")) }.joined(separator: " → ") + (c.count > 4 ? "…" : "")) {
                ForEach(c) { x in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(Int(x.desdeNm.rounded())) NM").font(Tema.mono(13)).foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(x.dependencia.distintivo).font(.subheadline.weight(.semibold))
                            Text(x.dependencia.donde).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(x.dependencia.mhz.first ?? "—").font(Tema.mono(16, .semibold))
                    }
                    .padding(.horizontal, 18).padding(.vertical, 7)
                }
            }
        }
    }

    // MARK: tus mínimos

    private var minimos: some View {
        let m = prep.minimos
        let puestos = [m.cruzadoKt > 0 ? "cruzado \(Int(m.cruzadoKt)) kt" : nil, m.techoFt > 0 ? "techo \(Formato.entero(Int(m.techoFt))) ft" : nil, m.visibilidadM > 0 ? "visibilidad \(Formato.horas(m.visibilidadM / 1000, decimales: 0)) km" : nil].compactMap { $0 }
        return Plegable(titulo: "Tus mínimos", detalle: puestos.isEmpty ? "Poné los tuyos y te aviso si el clima no llega" : puestos.joined(separator: " · ")) {
            VStack(spacing: 0) {
                minimo("Viento cruzado máximo", $prep.minimos.cruzadoKt, "kt")
                minimo("Techo mínimo", $prep.minimos.techoFt, "ft")
                minimo("Visibilidad mínima", Binding(get: { prep.minimos.visibilidadM / 1000 }, set: { prep.minimos.visibilidadM = $0 * 1000 }), "km")
                Text("Son tuyos, no los de la norma. El cruzado se mide en la pista más favorable, con las ráfagas.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 10)
            }
        }
    }

    private func minimo(_ t: String, _ v: Binding<Double>, _ u: String) -> some View {
        HStack { Text(t).font(.subheadline); Spacer(); CampoNumero(valor: v, unidad: u).accessibilityLabel(t) }.padding(.horizontal, 18).frame(minHeight: 44)
    }

    // MARK: presentar

    private func presentar(_ p: Preparado?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { Task { await armarPlan(p) } } label: {
                HStack(spacing: 8) {
                    if presentando { ProgressView().controlSize(.small) } else { Image(systemName: "doc.text") }
                    Text("Armar el plan de vuelo")
                }
                .font(.headline).foregroundStyle(Tema.cian)
                .frame(maxWidth: .infinity, minHeight: 50)
                .overlay { Capsule().strokeBorder(Tema.cian, lineWidth: 1.5) }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain).disabled(presentando)
            Text(errorAlPresentar ?? "El de EANA, con esta ruta, el avión, la hora y la alternativa ya puestos. Lo revisás y lo presentás vos.")
                .font(.caption).foregroundStyle(errorAlPresentar == nil ? .secondary : Tema.mal)
        }
        .padding(18)
        .overlay(alignment: .top) { Raya() }
    }

    private func armarPlan(_ p: Preparado?) async {
        presentando = true
        errorAlPresentar = nil
        defer { presentando = false }
        let paradas = activa.ruta.paradas.filter { !$0.sinUbicar }
        let nm = zip(activa.puntos, activa.puntos.dropFirst()).reduce(0) { $0 + Nav.distanciaNm($1.0.punto, $1.1.punto) }
        let ruta: [String: Any] = [
            "tokens": paradas.map(\.token),
            "puntos": paradas.map { x -> Any in x.esVia ? NSNull() : x.puntos.first.map { ["nombre": $0.nombre, "lat": $0.lat, "lon": $0.lon] as [String: Any] } ?? NSNull() },
            "altitudFt": activa.altitudFt,
            "minutos": p?.minutos ?? NSNull() as Any,
            "distanciaNm": nm,
            "litros": avion.flatMap { prep.litros[$0.id] } ?? NSNull() as Any,
            "salida": ISO8601DateFormatter().string(from: salida),
            "alternativa": activa.alternativa ?? NSNull() as Any,
            "conViento": p?.conViento ?? false,
        ]
        do {
            let (f, oficinas) = try await sesion.formularioDesdeLaRuta(ruta, avionId: activa.avionId)
            abrir(.plan(PlanParaEditar(id: UUID().uuidString.lowercased(), nuevo: true, formulario: f, oficinas: oficinas)))
        } catch { errorAlPresentar = error.localizedDescription }
    }
}

// MARK: - Piezas

private struct Raya: View { var body: some View { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) } }

private struct Encabezado: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View { Rotulo(t).padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 6).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { Raya() } }
}

/// Un bloque con su resumen a la vista, que se abre con un toque.
struct Plegable<Contenido: View>: View {
    let titulo: String
    let detalle: String
    @ViewBuilder var contenido: Contenido
    @State private var abierto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy(duration: 0.2)) { abierto.toggle() } } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(titulo).font(.subheadline.weight(.semibold))
                        Text(detalle).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    if Contenido.self != EmptyView.self { Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(abierto ? 180 : 0)) }
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(abierto ? "Abierto" : "Cerrado")
            if abierto { contenido.padding(.bottom, 8) }
        }
        .overlay(alignment: .top) { Raya() }
    }
}

struct SignoDeEstado: View {
    let estado: Preparado.Estado
    var body: some View {
        let (i, c, n): (String, Color, String) = switch estado {
        case .ok: ("checkmark.circle.fill", Tema.ok, "Bien")
        case .mirar: ("exclamationmark.triangle.fill", Tema.aviso, "Para mirar")
        case .mal: ("xmark.octagon.fill", Tema.mal, "En contra")
        case .nose: ("questionmark.circle", .secondary, "No se sabe")
        }
        Image(systemName: i).foregroundStyle(c).frame(width: 22).accessibilityLabel(n)
    }
}

private struct Renglon<Derecha: View>: View {
    let estado: Preparado.Estado
    let titulo: String
    let detalle: String?
    @ViewBuilder var derecha: Derecha
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SignoDeEstado(estado: estado)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.subheadline.weight(.semibold))
                if let detalle { Text(detalle).font(.footnote).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            derecha
        }
        .padding(.horizontal, 18).padding(.vertical, 9)
        .overlay(alignment: .top) { Raya() }
    }
}

/// Un aeródromo del plan: el clima a la hora en que pasás y sus NOTAM, en una línea; tocándolo, todo.
private struct AerodromoDelPlan: View {
    let a: Preparado.Aerodromo
    let abrirFicha: () -> Void
    @State private var abierto = false

    private var rol: String { ["salida": "Salida", "destino": "Destino", "alternativa": "Alternativa"][a.rol] ?? "Paso" }
    private var importantes: Int { (a.notams?.afectan ?? []).filter { $0.simple?.relevante != false }.count }
    private var estado: Preparado.Estado {
        if a.estado == .mal || a.estado == .mirar { return a.estado }
        if let n = a.notams { return importantes + n.revisar.count > 0 ? .mirar : a.estado }
        return .nose
    }
    private var notams: String {
        guard let n = a.notams else { return "No pude leer los NOTAM" }
        let t = n.afectan.count + n.revisar.count
        return t == 0 ? "Sin NOTAM a esa hora" : "\(t) NOTAM a esa hora"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy(duration: 0.2)) { abierto.toggle() } } label: {
                HStack(alignment: .center, spacing: 12) {
                    SignoDeEstado(estado: estado)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(a.codigo).font(Tema.mono(15, .semibold))
                            Text("\(rol) · \(a.hora ?? "a la hora de salir")").font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(a.peros.first ?? a.resumen).font(.subheadline)
                        Text(notams).font(.footnote).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(abierto ? 180 : 0))
                }
                .padding(.horizontal, 18).padding(.vertical, 9).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if abierto { detalle.padding(.leading, 52).padding(.trailing, 18).padding(.bottom, 14) }
        }
        .overlay(alignment: .top) { Raya() }
    }

    private var detalle: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(a.peros.dropFirst(), id: \.self) { Text($0).font(.subheadline).foregroundStyle(Tema.aviso) }
            ForEach(a.condiciones, id: \.self) { c in
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.de).font(.caption).foregroundStyle(.secondary)
                    Text([c.viento, c.visibilidad, c.nubes].compactMap { $0 }.joined(separator: " · ") + (c.tiempo.isEmpty ? "" : " · " + c.tiempo.joined(separator: ", "))).font(.subheadline)
                }
            }
            if let p = a.pista {
                Text("Pista \(p.cabecera): \(p.frenteKt >= 0 ? "\(p.frenteKt) kt de frente" : "\(-p.frenteKt) kt de cola"), \(p.cruzadoKt) kt cruzado").font(.subheadline.weight(.semibold))
            }
            if let e = a.estacion { Text("El pronóstico es de \(e).").font(.footnote).foregroundStyle(Tema.aviso) }
            ForEach([a.metar, a.taf].compactMap { $0 }, id: \.self) { Text($0).font(Tema.mono(12)).foregroundStyle(.secondary).textSelection(.enabled) }
            if let n = a.notams {
                ForEach(n.afectan) { notam($0, nil) }
                ForEach(n.revisar) { notam($0, "Revisá el horario") }
                if n.permanentes + n.enOtroHorario > 0 {
                    Text([n.permanentes > 0 ? "\(n.permanentes) permanentes" : nil, n.enOtroHorario > 0 ? "\(n.enOtroHorario) en otro horario" : nil].compactMap { $0 }.joined(separator: " y ") + ", en la ficha.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button("Abrir la ficha", action: abrirFicha).font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian).buttonStyle(.plain).frame(minHeight: 36)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func notam(_ n: Preparado.Aerodromo.Notam, _ aviso: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let s = n.simple {
                Text(s.titulo).font(.subheadline.weight(.semibold))
                ForEach(s.detalle, id: \.self) { Text($0).font(.footnote) }
                if let h = s.horario { Text(h).font(.footnote).foregroundStyle(.secondary) }
            }
            if let aviso { Text(aviso).font(.footnote.weight(.semibold)).foregroundStyle(Tema.aviso) }
            Text("\(n.codigo) \(n.original)").font(Tema.mono(11)).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
}

/// «Todo guardado»: lo que hace falta para volar esta ruta sin señal, qué está y qué falta. Mira los archivos, no
/// un recuerdo: iOS puede borrar lo guardado si le falta lugar.
struct TodoGuardado: View {
    let plan: Preparado?
    @ObservedObject private var activa = RutaActiva.shared
    @ObservedObject private var datos = DatosParaVolar.shared
    @EnvironmentObject var sesion: Sesion
    @State private var cartas: (listas: Int, total: Int)?
    @State private var terreno: Bool?
    @State private var bajando: String?

    private var notams: Bool { plan.map { p in !p.aerodromos.isEmpty && p.aerodromos.allSatisfy { $0.notams != nil } } ?? false }
    private var faltan: [String] {
        [cartas.map { $0.listas >= $0.total } == false ? "cartas" : nil, terreno == false ? "terreno" : nil, plan == nil ? "clima" : nil, notams ? nil : "NOTAM"].compactMap { $0 }
    }

    var body: some View {
        Plegable(titulo: "Para volar sin señal", detalle: bajando ?? (faltan.isEmpty ? "Está todo en el teléfono" : "Falta: \(faltan.joined(separator: ", "))")) {
            VStack(alignment: .leading, spacing: 0) {
                fila("Cartas del AIP", cartas.map { $0.total == 0 ? "Ninguna cubre la ruta" : "\($0.listas) de \($0.total) partes" } ?? "…", cartas.map { $0.listas >= $0.total } ?? false)
                fila("Terreno", terreno == true ? "Toda la ruta" : "Falta una parte", terreno == true)
                fila("Aeródromos, espacios y frecuencias", datos.bajadoEn.map { "Al día \(Formato.hace($0))" } ?? "Los que vinieron con la app", true)
                fila("Viento y clima", plan?.calculadoEn.map { "Leídos \(Formato.hace($0))" } ?? "Sin leer", plan != nil)
                fila("NOTAM", notams ? "De todos los aeródromos" : "Falta alguno: mirá el plan", notams)
                Button { Task { await bajar() } } label: {
                    Text(bajando ?? "Guardar lo que falta").font(.subheadline.weight(.semibold)).foregroundStyle(Tema.cian).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(bajando != nil)
            }
        }
        .task(id: activa.puntos) { await mirar() }
    }

    private func fila(_ t: String, _ d: String, _ ok: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "arrow.down.circle").foregroundStyle(ok ? Tema.ok : Tema.aviso).frame(width: 22).accessibilityLabel(ok ? "Está" : "Falta")
            Text(t).font(.subheadline)
            Spacer(minLength: 8)
            Text(d).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 18).frame(minHeight: 40)
    }

    private func mirar() async {
        let p = activa.puntos.map(\.punto), c = datos.datos?.cartas
        let r = await Task.detached { (c.map { CapaCarta.guardadas($0, p) }, Relieve.guardado(p)) }.value
        guard !Task.isCancelled else { return }
        cartas = r.0; terreno = r.1
    }

    private func bajar() async {
        bajando = "Guardando…"
        defer { bajando = nil }
        await datos.actualizarSiHaceFalta()
        let p = activa.puntos
        if let c = datos.datos?.cartas { _ = await CapaCarta.guardarParaVolar(c, p.map(\.punto)) { a, b in bajando = "Cartas: \(a) de \(b)" } }
        bajando = "Terreno…"
        _ = await CorteDeRuta.armar(p, espacios: [])
        bajando = "Clima y NOTAM…"
        await Preparacion.shared.calcular(Preparacion.shared.entrada(activa), sesion: sesion)
        await mirar()
    }
}
