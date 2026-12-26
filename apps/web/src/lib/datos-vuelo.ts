import type { armarMapa } from "./mapa-datos";
import { rangoEnPies } from "./firs";
import { AIRAC_CARTAS, CAPAS_CARTAS, type CapaCarta } from "./cartas-aip";
import { RESERVA_VFR_DIURNO_MIN, RESERVA_VFR_NOCTURNO_MIN } from "./combustible";
import { etiquetaCorredor, informacionCorredor, puntosVfr, reglas, SUR_DEL_2, type CorredorVfr } from "./corredores-vfr";
import { getAirport, leerFichasMadhel, PISTA_CERRADA } from "./airports";
import { pistasDesdeMadhel } from "./briefing";
import { allAerovias } from "./aerovias";
import { allFixes } from "./fixes";
import { circuitoDe } from "./circuito";
import { frecuencia } from "./puntos";
import { VISUALES, type DatosAerodromoVisual } from "./procedimientos-visuales";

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

export interface CircuitoVuelo {
  /** Por cabecera: "I", "D" o null si publica algo que no se entendió. */
  lados: Record<string, "I" | "D" | null>;
  alturaFt: number | null;
  alturaMaxFt: number | null;
  texto: string;
  fuente: string;
}

export interface DatosVuelo {
  esquema: number;
  version: string;
  /**
   * [icao, local, nombre, lat, lon, controlado, canal de llamada, torre, variación oeste (MADHEL), tamaño,
   * pistas]. Cada pista: ["05/23", rumbo **verdadero** de la primera cabecera, largo en pies o null]. Las de
   * MADHEL salen del número de la pista (aproximado a 10°): sirven para dibujarla, no para medir.
   * Desde la 0.15: la elevación en pies y **el circuito publicado** (`lib/circuito.ts`), sólo si publica algo:
   * sin nada, la app usa la regla general (`circuitoGeneral`).
   */
  aerodromos: [string, string, string, number, number, boolean | null, string[], { distintivo: string; mhz: string[] } | null, number | null, string, [string, number, number | null][],
    number | null, CircuitoVuelo | null][];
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
    /** La franja con su ancho de verdad, para dibujarla (`bandaDeCorredor`). */
    banda: [number, number][];
  }[];
  /**
   * Los puntos de una ruta que no son aeródromos (app 0.11): con esto el teléfono ubica la ruta entera
   * sin red, con la misma precedencia que `/api/puntos` (aeródromo, radioayuda, fix), y los dibuja.
   */
  /** [ident, tipo, nombre, lat, lon, frecuencia ya escrita] */
  radioayudas: [string, string, string, number, number, string | null][];
  /** [designador, lat, lon] */
  fixes: [string, number, number][];
  /** [código que se escribe en la ruta, nombre, lat, lon] */
  puntosVfr: [string, string, number, number][];
  /** [designador, puntos en orden] */
  aerovias: [string, string[]][];
  /** Los procedimientos visuales de Morón (indicativos: vale la carta). */
  visuales: Pick<DatosAerodromoVisual, "fuente" | "precision" | "procedimientos" | "referencias" | "vias" | "fuenteVias">;
  sectores: { nombre: string; poligono: [number, number][]; techoFt: number; informacion: string | null }[];
  /** De qué lado va el circuito donde nadie publica otra cosa, y de dónde sale (invariante 6). */
  circuitoGeneral: { lado: "I" | "D"; fuente: string };
  /** Las cartas del AIP que se ven en el Mapa (`lib/cartas-aip.ts`): el ciclo va en la URL de cada tesela. */
  cartas: { airac: string; capas: CapaCarta[] };
  /**
   * La reserva final de combustible VFR de la RAAC 91.151(a) (`lib/combustible.ts`): la app la usa
   * para el mínimo para salir, sin escribir la norma de memoria (invariante 6).
   */
  reservaVfr: { diurnoMin: number; nocturnoMin: number; fuente: string };
}

function mhzDe(d: { sectores: { nombre: string | null; mhz: string[] }[] }): string[] {
  return d.sectores.flatMap((s) => (s.nombre ? s.mhz.map((m) => `${m} (${s.nombre!.toLowerCase()})`) : s.mhz));
}

/** Las pistas para dibujarlas: las de `runways.tsv` (con el AIP) y, si no hay, las abiertas de MADHEL. */
function pistasDe(codigo: string, fichas: ReturnType<typeof leerFichasMadhel>): [string, number, number | null][] {
  const a = getAirport(codigo);
  if (!a) return [];
  const pistas = a.pistas?.length
    ? a.pistas
    : pistasDesdeMadhel((a.local ? (fichas.get(a.local)?.pistas ?? []) : []).filter((t) => !PISTA_CERRADA.test(t)), a.variacionW);
  return pistas.map((p) => [`${p.le}/${p.he}`, Math.round(p.rumboT * 10) / 10, p.largoFt ?? null]);
}

export function armarDatosVuelo(mapa: Mapa, version: string): DatosVuelo {
  const fichas = leerFichasMadhel();
  return {
    esquema: ESQUEMA_DATOS_VUELO,
    version,
    aerodromos: mapa.aerodromos.map((f) => {
      const [icao, local, nombre, lat, lon, tamano, controlado, canal, torre] = f as unknown as [
        string, string, string, number, number, unknown, boolean | null, { mhz: string[] } | null,
        { distintivo: string; sectores: { nombre: string | null; mhz: string[] }[] } | null,
      ];
      const canales = canal?.mhz ?? [];
      const pistas = pistasDe(icao || local, fichas);
      const c = circuitoDe(icao, local, pistas);
      return [icao, local, nombre, lat, lon, controlado, canales, torre ? { distintivo: torre.distintivo, mhz: mhzDe(torre) } : null,
        getAirport(icao || local)?.variacionW ?? null, String(tamano ?? "S"), pistas,
        getAirport(icao || local)?.elevation ?? null,
        c?.textos.length ? { lados: c.lados, alturaFt: c.alturaFt, alturaMaxFt: c.alturaMaxFt, texto: c.textos.join(". "), fuente: c.fuente } : null];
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
        banda: c.banda as [number, number][],
      };
    }),
    radioayudas: mapa.radioayudas.map((r) => {
      const [ident, tipo, nombre, lat, lon, khz] = r as [string, string, string, number, number, number | null];
      return [ident, tipo, nombre, lat, lon, frecuencia(khz ?? undefined, tipo)];
    }),
    fixes: allFixes().map((f) => [f.designador, f.lat, f.lon]),
    puntosVfr: [...puntosVfr(mapa.vfr.corredores as CorredorVfr[])].map(([codigo, p]) => [codigo, p.nombre, p.lat, p.lon]),
    aerovias: allAerovias().map((a) => [a.designador, a.puntos]),
    visuales: {
      fuente: VISUALES.fuente, precision: VISUALES.precision, procedimientos: VISUALES.procedimientos,
      referencias: VISUALES.referencias, vias: VISUALES.vias, fuenteVias: VISUALES.fuenteVias,
    },
    sectores: mapa.vfr.sectores.map((s) => ({ nombre: s.nombre, poligono: s.poligono as [number, number][], techoFt: s.techoFt, informacion: s.informacion })),
    circuitoGeneral: { lado: "I", fuente: "RAAC 91.128(a)(3)" },
    cartas: { airac: AIRAC_CARTAS, capas: CAPAS_CARTAS },
    reservaVfr: { diurnoMin: RESERVA_VFR_DIURNO_MIN, nocturnoMin: RESERVA_VFR_NOCTURNO_MIN, fuente: "RAAC 91.151(a)" },
  };
}
