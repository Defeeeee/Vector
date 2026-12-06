import type { armarMapa } from "./mapa-datos";
import { rangoEnPies } from "./firs";
import { etiquetaCorredor, informacionCorredor, reglas, SUR_DEL_2, type CorredorVfr } from "./corredores-vfr";

/**
 * **Lo que la app de iOS necesita para volar sin red** (plan 12, 0.5): los espacios aéreos, las FIR,
 * los corredores y sectores VFR y los aeródromos, sacados de `armarMapa` (lo mismo que dibuja el
 * Mapa). La app hace en el teléfono el aviso de espacios y "con quién hablás"
 * (`apps/ios/Vector/Vuelo/EnVuelo.swift`, gemelo de `aviso-espacios.ts` y `dependenciasEn`), pero
 * **no interpreta texto del AIP**: los límites verticales (`rangoEnPies`), el ancho y el techo de
 * cada corredor y su etiqueta llegan ya resueltos de acá.
 *
 * Estático y sin datos del piloto, como el paquete sin señal.
 */

export const ESQUEMA_DATOS_VUELO = 1;

type Mapa = ReturnType<typeof armarMapa>;

export interface DatosVuelo {
  esquema: number;
  version: string;
  /** [icao, local, nombre, lat, lon, controlado, canal de llamada, torre] */
  aerodromos: [string, string, string, number, number, boolean | null, string[], { distintivo: string; mhz: string[] } | null][];
  espacios: {
    id: string;
    tipo: "ATZ" | "CTR" | "TMA";
    nombre: string;
    limites: string;
    /** `null` si el texto no se entiende: la app avisa igual, "límites verticales sin confirmar". */
    pisoFt: number | null;
    techoFt: number | null;
    /** El piso es sobre el terreno: no se compara con la altura GPS. */
    pisoAgl: boolean;
    poligono: [number, number][];
    huecos: [number, number][][];
    /** Con quién se habla adentro, con los sectores ya escritos ("120.5 (norte)"). */
    dependencia: { distintivo: string; mhz: string[] } | null;
  }[];
  firs: {
    nombre: string;
    poligono: [number, number][];
    bordes: [number, number][][];
    centro: { distintivo: string; sectores: { nombre: string | null; mhz: string[] }[] } | null;
    lineaSectores: [number, number][] | null;
  }[];
  corredores: {
    nombre: string;
    eje: [number, number][];
    agl: boolean;
    dentro: { mediaNm: number; techoFt: number };
    fuera: { mediaNm: number; techoFt: number };
    /** El Nº 2 de Baires: del lado sur del eje, dentro de la CTR, sólo esto (ENR 3.3). */
    surDentroNm: number | null;
    informacion: string | null;
  }[];
  sectores: { nombre: string; poligono: [number, number][]; techoFt: number; informacion: string | null }[];
}

function mhzDe(d: { sectores: { nombre: string | null; mhz: string[] }[] }): string[] {
  return d.sectores.flatMap((s) => (s.nombre ? s.mhz.map((m) => `${m} (${s.nombre!.toLowerCase()})`) : s.mhz));
}

export function armarDatosVuelo(mapa: Mapa, version: string): DatosVuelo {
  return {
    esquema: ESQUEMA_DATOS_VUELO,
    version,
    aerodromos: mapa.aerodromos.map((f) => {
      const [icao, local, nombre, lat, lon, , controlado, canal, torre] = f as unknown as [
        string, string, string, number, number, unknown, boolean | null, { mhz: string[] } | null,
        { distintivo: string; sectores: { nombre: string | null; mhz: string[] }[] } | null,
      ];
      const canales = canal?.mhz ?? [];
      return [icao, local, nombre, lat, lon, controlado, canales, torre ? { distintivo: torre.distintivo, mhz: mhzDe(torre) } : null];
    }),
    espacios: mapa.espacios.map((e) => {
      const r = rangoEnPies(e.limites);
      return {
        id: e.id,
        tipo: e.tipo,
        nombre: e.nombre,
        limites: e.limites,
        pisoFt: r ? r.piso : null,
        techoFt: r ? r.techo : null,
        pisoAgl: /AGL/i.test(e.limites),
        poligono: e.poligono as [number, number][],
        huecos: (e.huecos ?? []) as [number, number][][],
        dependencia: e.dependencia ? { distintivo: e.dependencia.distintivo, mhz: mhzDe(e.dependencia) } : null,
      };
    }),
    firs: mapa.firs.map((f) => ({
      nombre: f.nombre,
      poligono: f.poligono as [number, number][],
      bordes: f.bordes as [number, number][][],
      centro: f.centro,
      lineaSectores: (f.lineaSectores ?? null) as [number, number][] | null,
    })),
    corredores: mapa.vfr.corredores.map((c) => {
      const r = reglas(c as CorredorVfr);
      return {
        nombre: etiquetaCorredor(c as CorredorVfr),
        eje: c.eje.map((p) => [p.lat, p.lon] as [number, number]),
        agl: r.agl,
        dentro: r.dentro,
        fuera: r.fuera,
        surDentroNm: c.zona !== "cordoba" && c.numero === "2" ? SUR_DEL_2 : null,
        informacion: informacionCorredor(c as CorredorVfr),
      };
    }),
    sectores: mapa.vfr.sectores.map((s) => ({ nombre: s.nombre, poligono: s.poligono as [number, number][], techoFt: s.techoFt, informacion: s.informacion })),
  };
}
