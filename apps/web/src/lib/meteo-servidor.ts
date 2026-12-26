import { getAirport } from "@/lib/airports";
import { distanciaNmPrecisa } from "@/lib/distance";
import { METAR_STATIONS } from "@/lib/estaciones-meteo";

/**
 * El METAR y el TAF de varios aeródromos en dos pedidos a aviationweather.gov: el propio o, si no
 * publica, el de la estación más cercana a menos de 60 NM, diciendo cuál. Salió de
 * `/api/plan-de-vuelo/meteo` para que lo use también `/api/app/preparar`.
 */
const RADIO_NM = 60;

export interface Informe {
  estacion: string;
  /** 0 si es del propio aeródromo. */
  distanciaNm: number;
  crudo: string;
}
export interface MeteoDeAerodromo {
  metar: (Informe & { hora: string | number | null }) | null;
  taf: Informe | null;
  /** `false` si el servicio no contestó: "no se pudo leer" no es "no publica" (invariante 2). */
  metarLeido: boolean;
  tafLeido: boolean;
}

function opciones(codigo: string): { icao: string; distanciaNm: number }[] {
  const a = getAirport(codigo);
  const propio = { icao: codigo, distanciaNm: 0 };
  if (!a || typeof a.lat !== "number" || typeof a.lon !== "number") return [propio];
  const cerca = METAR_STATIONS.map((e) => ({ icao: e.icao, distanciaNm: distanciaNmPrecisa(a.lat!, a.lon!, e.lat, e.lon) }))
    .filter((e) => e.icao !== codigo && e.distanciaNm <= RADIO_NM)
    .sort((x, y) => x.distanciaNm - y.distanciaNm)
    .slice(0, 2);
  return [propio, ...cerca];
}

const pedir = (url: string) =>
  fetch(url, { headers: { "User-Agent": "Vector-Flight-Log-App" }, next: { revalidate: 300 }, signal: AbortSignal.timeout(10000) });

export async function meteoDe(codigos: string[]): Promise<Map<string, MeteoDeAerodromo>> {
  const de = new Map(codigos.map((c) => [c, opciones(c)]));
  const ids = [...new Set([...de.values()].flatMap((o) => o.map((e) => e.icao)))].filter((x) => /^[A-Z]{4}$/.test(x));
  const [metares, tafs] = ids.length
    ? await Promise.all([
        // Sin informes contesta 204, sin cuerpo: se leyó y no hay.
        pedir(`https://aviationweather.gov/api/data/metar?ids=${ids.join(",")}&format=json`)
          .then(async (r) => (r.status === 204 ? [] : r.ok ? ((await r.json()) as { icaoId?: string; rawOb?: string; obsTime?: number; reportTime?: string }[]) : null))
          .catch(() => null),
        pedir(`https://aviationweather.gov/api/data/taf?ids=${ids.join(",")}&format=raw`)
          .then((r) => (r.ok ? r.text() : null))
          .catch(() => null),
      ])
    : [[], ""];

  const metarDe = new Map((Array.isArray(metares) ? metares : []).filter((m) => m.icaoId && m.rawOb).map((m) => [m.icaoId!, m]));
  const tafDe = new Map(
    (tafs ?? "")
      .split(/\n(?=TAF\s)/)
      .map((t) => t.trim())
      .filter(Boolean)
      .map((t) => [/^TAF\s+(?:(?:AMD|COR)\s+)*([A-Z]{4})/.exec(t)?.[1] ?? "", t] as const),
  );
  return new Map(
    codigos.map((c) => {
      const o = de.get(c)!;
      const m = o.find((e) => metarDe.has(e.icao));
      const t = o.find((e) => tafDe.has(e.icao));
      const crudo = m ? metarDe.get(m.icao)! : null;
      return [
        c,
        {
          metar: m && crudo ? { estacion: m.icao, distanciaNm: Math.round(m.distanciaNm), crudo: crudo.rawOb!, hora: crudo.reportTime ?? crudo.obsTime ?? null } : null,
          taf: t ? { estacion: t.icao, distanciaNm: Math.round(t.distanciaNm), crudo: tafDe.get(t.icao)! } : null,
          metarLeido: Array.isArray(metares),
          tafLeido: tafs !== null,
        },
      ];
    }),
  );
}
