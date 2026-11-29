/**
 * El tráfico cercano de la pantalla de vuelo (3.58.0): la foto que deja el grabador ADS-B del VPS
 * en cada vuelta (`grabador_adsb.py`, `ADSB_TRAFICO`), filtrada alrededor del avión.
 *
 * **Es ayuda, no anticolisión**: llega por internet con decenas de segundos de atraso, sólo ve a
 * quien transmite ADS-B y lo escucha una antena de adsb.fi, y la altura es la barométrica del otro
 * avión (la propia es la del GPS). La pantalla lo dice. adsb.fi es para uso no comercial.
 */
import { distanciaNmPrecisa } from "@/lib/distance";
import { normalizarMatricula } from "@/lib/importar-libro";

export interface AvionTrafico {
  hex: string;
  /** Matrícula, si adsb.fi la conoce. */
  r: string | null;
  /** Indicativo de vuelo, si transmite uno. */
  vuelo: string | null;
  tipo: string | null;
  lat: number;
  lon: number;
  /** Altitud barométrica (ft), o null si no la manda. */
  altFt: number | null;
  gsKt: number | null;
  track: number | null;
  distanciaNm: number;
}

export interface FotoTrafico {
  t: string;
  ac: { hex: string; r?: string | null; vuelo?: string | null; tipo?: string | null; lat: number; lon: number; alt?: number | string | null; gs?: number | null; track?: number | null }[];
}

/** Más vieja que esto, la foto no se muestra: el tráfico ya se movió. */
export const FOTO_VIEJA_S = 60;
export const RADIO_TRAFICO_NM = 20;
export const MAX_AVIONES = 30;

export type Trafico = { estado: "ok"; edadS: number; aviones: AvionTrafico[] } | { estado: "viejo" | "sin-datos"; edadS: number | null; aviones: [] };

const num = (x: unknown): number | null => (typeof x === "number" && Number.isFinite(x) ? x : null);

export function traficoCerca(foto: FotoTrafico | null, lat: number, lon: number, ahoraMs: number, excluir: string | null = null, radioNm = RADIO_TRAFICO_NM): Trafico {
  if (!foto || !Array.isArray(foto.ac)) return { estado: "sin-datos", edadS: null, aviones: [] };
  const edadS = Math.round((ahoraMs - Date.parse(foto.t)) / 1000);
  if (!Number.isFinite(edadS) || edadS > FOTO_VIEJA_S) return { estado: "viejo", edadS: Number.isFinite(edadS) ? edadS : null, aviones: [] };
  const propio = excluir ? normalizarMatricula(excluir) : "";
  const aviones: AvionTrafico[] = [];
  for (const a of foto.ac) {
    // En tierra ("ground") no es tráfico para el que vuela.
    if (a.alt === "ground") continue;
    if (propio && a.r && normalizarMatricula(a.r) === propio) continue;
    const d = distanciaNmPrecisa(lat, lon, a.lat, a.lon);
    if (!(d <= radioNm)) continue;
    aviones.push({ hex: a.hex, r: a.r ?? null, vuelo: a.vuelo ?? null, tipo: a.tipo ?? null, lat: a.lat, lon: a.lon, altFt: num(a.alt), gsKt: num(a.gs), track: num(a.track), distanciaNm: d });
  }
  aviones.sort((x, y) => x.distanciaNm - y.distanciaNm);
  return { estado: "ok", edadS: Math.max(0, edadS), aviones: aviones.slice(0, MAX_AVIONES) };
}

/** Cómo se rotula un avión en el mapa: su matrícula o indicativo, y la altitud en cientos de pies. */
export function rotuloTrafico(a: AvionTrafico): string {
  const quien = a.r || a.vuelo || a.hex.toUpperCase();
  return a.altFt !== null ? `${quien} · ${String(Math.round(a.altFt / 100)).padStart(3, "0")}` : quien;
}
