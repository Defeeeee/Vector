import { NextRequest, NextResponse } from "next/server";
import { getAirport } from "@/lib/airports";
import { frescura, horaDeObservacion } from "@/lib/frescura";
import { clasificarNotam, horaZ, parsearTaf, tafALaHora, ventanaDelVuelo, vigenciaNotam, type ClaseNotam } from "@/lib/meteo-plan";
import { meteoDe } from "@/lib/meteo-servidor";
import { notamsDeAnac } from "@/lib/notams-anac";

/**
 * METAR, TAF y NOTAM de los aeródromos de un plan de vuelo, **a la hora del vuelo**
 * (`lib/meteo-plan.ts`): el TAF recortado a la salida (para el aeródromo de salida) o a la
 * llegada (destino y alternativas), y los NOTAM cruzados con la ventana del vuelo.
 *
 * `?ad=salida:SADF&ad=destino:SADM&ad=alternativa:SADP&salida=<ISO>&llegada=<ISO>`.
 *
 * Un aeródromo sin METAR o sin TAF toma el de la estación más cercana a menos de 60 NM, y
 * lo dice. Todo lo que se muestra va escrito desde acá (invariante 1).
 *
 * Pide sesión: son hasta seis consultas a servicios de afuera por pedido.
 */

const ROLES = { salida: "Salida", destino: "Destino", alternativa: "Alternativa" } as const;
type Rol = keyof typeof ROLES;

export async function GET(req: NextRequest) {
  if (!req.cookies.get("session_token")) return NextResponse.json({ error: "Sin sesión" }, { status: 401 });
  const q = req.nextUrl.searchParams;
  const salida = Date.parse(q.get("salida") ?? "");
  const llegada = Date.parse(q.get("llegada") ?? "");
  if (!Number.isFinite(salida) || !Number.isFinite(llegada) || llegada < salida) {
    return NextResponse.json({ error: "Faltan la salida y la llegada" }, { status: 400 });
  }
  const aeros = q
    .getAll("ad")
    .map((x) => x.split(":"))
    .filter((p): p is [Rol, string] => p.length === 2 && p[0] in ROLES && /^[A-Z0-9]{3,4}$/.test(p[1]))
    .slice(0, 4);
  if (aeros.length === 0) return NextResponse.json({ error: "Sin aeródromos" }, { status: 400 });

  const ahora = new Date();
  const ventana = ventanaDelVuelo(salida, llegada);

  const [meteo, notams] = await Promise.all([
    meteoDe([...new Set(aeros.map(([, c]) => c))]),
    Promise.all([...new Set(aeros.map(([, c]) => c))].map(async (c) => [c, await notamsDeAnac(c)] as const)),
  ]);
  const notamsDe = new Map(notams);

  const aerodromos = aeros.map(([rol, codigo]) => {
    const hora = rol === "salida" ? salida : llegada;
    const { metar: m, taf: t } = meteo.get(codigo)!;
    const observado = m ? horaDeObservacion(m.hora, m.crudo, ahora) : null;
    const f = m ? frescura(observado, ahora) : null;
    // `observadoEn` viaja aparte de `hace`: "hace 12 min" queda escrito al armar la respuesta, y si el
    // service worker la contesta desde lo guardado (3.46.0) la pantalla recalcula la edad con la hora.
    const metar = m ? { estacion: m.estacion, distanciaNm: m.distanciaNm || null, texto: m.crudo, hace: f?.texto ?? null, viejo: f ? f.nivel !== "fresco" : true, observadoEn: observado ? observado.toISOString() : null } : null;

    const parseado = t ? parsearTaf(t.crudo, ahora.toISOString()) : null;
    const lineas = parseado ? tafALaHora(parseado, hora) : null;
    const taf = t && parseado
      ? {
          estacion: t.estacion,
          distanciaNm: t.distanciaNm || null,
          lineas,
          // El crudo y la hora (3.62.0): la pantalla lo dibuja por franjas en hora argentina.
          crudo: t.crudo,
          horaMs: hora,
          // Fuera de la validez: se dice hasta cuándo llega, no se inventa.
          aviso: lineas ? null : hora >= parseado.hasta ? `El TAF llega hasta las ${horaZ(parseado.hasta)}: todavía no cubre tu hora.` : `El TAF empieza a las ${horaZ(parseado.desde)}.`,
        }
      : null;

    const lista = notamsDe.get(codigo);
    const porClase = (clase: ClaseNotam) =>
      (lista ?? [])
        .filter((n) => clasificarNotam(n, ventana) === clase)
        .map((n) => ({ codigo: n.codigo, texto: n.textoEsp, original: n.texto, vigencia: vigenciaNotam(n) }));

    return {
      rol: ROLES[rol],
      codigo,
      hora: horaZ(hora),
      // Para leer el METAR como en la ficha: la altitud de densidad y la cabecera que conviene.
      elevacionFt: getAirport(codigo)?.elevation ?? undefined,
      pistas: getAirport(codigo)?.pistas ?? [],
      metar,
      taf,
      notams: lista === null || lista === undefined
        ? null
        : { afectan: porClase("afecta"), revisar: porClase("revisar"), noEnTuHorario: porClase("noEnTuHorario"), permanentes: porClase("permanente") },
    };
  });

  return NextResponse.json({ ventana: `${horaZ(ventana.desde)} – ${horaZ(ventana.hasta)}`, aerodromos });
}
