import { NextRequest, NextResponse } from "next/server";
import { windTriangle } from "@/lib/aviation";
import { getAirport } from "@/lib/airports";
import { pistasDesdeMadhel } from "@/lib/briefing";
import { distanciaNmPrecisa } from "@/lib/distance";
import { fichaConLoDelPiloto } from "@/lib/ficha-servidor";
import { horaDeObservacion } from "@/lib/frescura";
import { armarInicio } from "@/lib/inicio";
import { leerDatosDelInicio } from "@/lib/inicio-servidor";
import { meteoDe } from "@/lib/meteo-servidor";
import { rumboVerdadero } from "@/lib/navegacion";
import { leerPerfil } from "@/lib/peso-balanceo";
import { leerPedidoPreparar, preparar, type AerodromoEntrada, type Rol } from "@/lib/preparar-app";
import { horasDeMitadDeTramo, MAX_PUNTOS_VIENTO } from "@/lib/viento-ruta";
import { vientosDeOpenMeteo, type VientoPronosticado } from "@/lib/viento-servidor";
import { altitudesPorDefecto, IAS_ASCENSO_KT, REGIMEN_ASCENSO_FPM, vientosPorAltitud } from "@/lib/vientos-por-altitud";

/**
 * **Planificar** en la app de iOS (0.14): la ruta, el avión, la altitud y la hora de salida, y de
 * vuelta todo lo que depende de eso (`lib/preparar-app.ts`): la tabla de altitudes con el viento, la
 * llegada, la luz, el combustible con la alternativa, el peso, el tiempo y los NOTAM a la hora de
 * pasar por cada aeródromo y la lista de "¿Salgo?".
 *
 * El avión y el estado del piloto salen del backend con el token de la app, nunca del pedido. A ANAC
 * no se le pregunta desde acá: si la descarga de NOTAM no está al día, `pedirNotams` le dice a la
 * app cuáles buscar, y ella vuelve con eso (como `/api/app/aerodromo`).
 */
export const dynamic = "force-dynamic";

/** Los aeródromos que se miran: salida, destino, alternativa y hasta tres del medio. */
const MAX_DE_PASO = 3;
/** Con otra hora u otro lugar el pronóstico no llega. */
const ALCANCE_VIENTO_MS = 15 * 24 * 3600_000;

export async function POST(req: NextRequest) {
  const auth = req.headers.get("authorization");
  if (!auth?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const p = leerPedidoPreparar(await req.json().catch(() => null));
  if ("error" in p) return NextResponse.json({ error: p.error }, { status: 400 });

  const lectura = await leerDatosDelInicio(auth);
  if ("error" in lectura && lectura.status === 401) return NextResponse.json({ error: lectura.error }, { status: 401 });
  const datos = "datos" in lectura ? lectura.datos : null;
  // Sin poder leer el Hangar no hay avión: no se inventa uno.
  const avion = datos?.aircraft.find((a) => a.id === p.avionId) ?? null;
  const tas = avion?.cruise_tas_kt && avion.cruise_tas_kt > 0 ? avion.cruise_tas_kt : null;
  const consumo = avion?.fuel_burn_lph && avion.fuel_burn_lph > 0 ? avion.fuel_burn_lph : null;

  const ahora = new Date();
  const { puntos } = p;
  const tramos = puntos.slice(1).map((b, i) => ({
    distanciaNm: distanciaNmPrecisa(puntos[i].lat, puntos[i].lon, b.lat, b.lon),
    cursoT: rumboVerdadero(puntos[i], b),
  }));
  const distanciaNm = tramos.reduce((s, t) => s + t.distanciaNm, 0);
  const origen = puntos[0], destino = puntos[puntos.length - 1];
  const alt = p.alternativa ? getAirport(p.alternativa) : null;
  const alternativa = alt && alt.lat !== undefined && alt.lon !== undefined ? { ap: alt, lat: alt.lat, lon: alt.lon } : null;
  const legAlt = alternativa
    ? { distanciaNm: distanciaNmPrecisa(destino.lat, destino.lon, alternativa.lat, alternativa.lon), cursoT: rumboVerdadero(destino, alternativa) }
    : null;

  const apOrigen = getAirport(origen.codigo), apDestino = getAirport(destino.codigo);
  const elevaciones = [apOrigen?.elevation, apDestino?.elevation].filter((x): x is number => typeof x === "number");
  const elevacionMaxFt = elevaciones.length ? Math.max(...elevaciones) : null;
  const altitudes = [...new Set([...altitudesPorDefecto(elevacionMaxFt), p.altitudFt])].sort((a, b) => a - b);

  // El viento en la mitad de cada tramo, a la hora de pasar, más el tramo a la alternativa.
  const medios = tramos.map((_, i) => ({ lat: (puntos[i].lat + puntos[i + 1].lat) / 2, lon: (puntos[i].lon + puntos[i + 1].lon) / 2 }));
  const dists = tramos.map((t) => t.distanciaNm);
  if (alternativa && legAlt) {
    medios.push({ lat: (destino.lat + alternativa.lat) / 2, lon: (destino.lon + alternativa.lon) / 2 });
    dists.push(legAlt.distanciaNm);
  }
  const horas = horasDeMitadDeTramo(p.salida.getTime(), dists, tas ?? 0);
  const alcanza =
    medios.length <= MAX_PUNTOS_VIENTO && Math.min(...horas) > ahora.getTime() - 24 * 3600_000 && Math.max(...horas) < ahora.getTime() + ALCANCE_VIENTO_MS;

  const codigos: { rol: Rol; codigo: string; nombre: string; avance: number }[] = [];
  let recorrido = 0;
  puntos.forEach((x, i) => {
    if (i > 0) recorrido += tramos[i - 1].distanciaNm;
    const ap = getAirport(x.codigo);
    // Un fix con el mismo código que un aeródromo no es ese aeródromo: tiene que estar ahí.
    if (!ap || ap.lat === undefined || ap.lon === undefined || distanciaNmPrecisa(ap.lat, ap.lon, x.lat, x.lon) > 3) return;
    const rol: Rol = i === 0 ? "salida" : i === puntos.length - 1 ? "destino" : "paso";
    if (rol === "paso" && codigos.filter((c) => c.rol === "paso").length >= MAX_DE_PASO) return;
    codigos.push({ rol, codigo: ap.icao, nombre: ap.name, avance: distanciaNm > 0 ? recorrido / distanciaNm : 0 });
  });
  if (alternativa) codigos.push({ rol: "alternativa", codigo: alternativa.ap.icao, nombre: alternativa.ap.name, avance: 1 });

  const [viento, meteo] = await Promise.all([
    alcanza ? vientosDeOpenMeteo(medios.map((m, i) => ({ ...m, horaMs: horas[i] })), altitudes) : Promise.resolve(null),
    meteoDe([...new Set(codigos.map((c) => c.codigo))]),
  ]);
  const vientos = viento && "vientos" in viento ? viento.vientos : null;
  // `vientos[p][a]` a `[a][t]`, sin el tramo de la alternativa.
  const deAltitud = (a: number): (VientoPronosticado | null)[] => tramos.map((_, t) => vientos?.[t]?.[a] ?? null);
  const iElegida = altitudes.indexOf(p.altitudFt);

  const filas =
    vientos && tas
      ? vientosPorAltitud({
          tramos, tasKt: tas, altitudesFt: altitudes, vientos: altitudes.map((_, a) => deAltitud(a)),
          ascenso: { iasKt: Math.min(IAS_ASCENSO_KT, tas), regimenFpm: REGIMEN_ASCENSO_FPM, elevacionFt: apOrigen?.elevation ?? 0 },
          consumoLh: consumo, variacionW: apOrigen?.variacionW ?? null, elevacionMaxFt,
        })
      : null;

  let alternativaGsKt: number | null = null;
  const vAlt = legAlt ? vientos?.[tramos.length]?.[iElegida] : null;
  if (legAlt && vAlt && tas) {
    const t = windTriangle({ course: legAlt.cursoT, tas, windDir: vAlt.direccion, windSpeed: vAlt.velocidad });
    if (!t.impossible && t.groundSpeed > 0) alternativaGsKt = t.groundSpeed;
  }

  const pedirNotams: { codigo: string; indicador: string }[] = [];
  const aerodromos: AerodromoEntrada[] = codigos.map((c) => {
    const ap = getAirport(c.codigo)!;
    const ficha = fichaConLoDelPiloto(ap.icao, null, p.notams[ap.icao] ?? null);
    if (ficha.notams === null) pedirNotams.push({ codigo: ap.icao, indicador: ficha.indicator });
    const m = meteo.get(c.codigo);
    return {
      ...c, lat: ap.lat!, lon: ap.lon!,
      pistas: ap.pistas?.length ? ap.pistas : pistasDesdeMadhel(ficha.madhel?.runways ?? [], ap.variacionW),
      metar: m?.metar ? { ...m.metar, observado: horaDeObservacion(m.metar.hora, m.metar.crudo, ahora) } : null,
      taf: m?.taf ?? null,
      metarLeido: m?.metarLeido ?? false,
      tafLeido: m?.tafLeido ?? false,
      notams: ficha.notams,
    };
  });

  const r = preparar({
    ahora, salida: p.salida, altitudFt: p.altitudFt, distanciaNm, origen, destino,
    avion: avion ? { tasKt: tas, consumoLh: consumo, tanqueL: avion.fuel_capacity_l ?? null, perfil: leerPerfil(avion.peso_balanceo) } : null,
    hayAvionElegido: p.avionId !== null,
    filas, terrenoFt: p.terrenoFt, alternativaNm: legAlt?.distanciaNm ?? null, alternativaGsKt,
    litros: p.litros, cargas: p.cargas, minimos: p.minimos, aerodromos,
    // Con la fecha del vuelo: un CMA que vence antes de salir no sirve.
    piloto: datos ? armarInicio(datos, p.salida).estado : null,
  });
  return NextResponse.json(
    {
      ...r,
      alternativaNm: legAlt?.distanciaNm ?? null,
      // El de cada tramo a la altitud elegida: el NavLog de la app usa el mismo.
      vientos: vientos && iElegida >= 0 ? deAltitud(iElegida).map((v) => (v ? { direccion: v.direccion, velocidad: v.velocidad } : null)) : null,
      pedirNotams,
    },
    { headers: { "Cache-Control": "no-store" } },
  );
}
