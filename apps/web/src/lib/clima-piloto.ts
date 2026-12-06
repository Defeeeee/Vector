/**
 * El METAR y el TAF leídos para el piloto (3.61.0): los mismos grupos que `metar-simple.ts` (que
 * habla para la familia que mira un vuelo), pero como datos —viento, visibilidad, techo, tiempo—
 * para dibujarlos, cruzarlos con las pistas y armar el pronóstico por franjas. Puro y testeado.
 *
 * **Lo que no entiende no lo inventa** (invariante 2): un grupo desconocido se ignora y el dato
 * queda `null`, y la pantalla muestra siempre el texto crudo. La categoría (VFR, MVFR, IFR, LIFR)
 * es la de aviationweather.gov —la misma que manda con el METAR—, no los mínimos de la RAAC 91:
 * la pantalla lo dice.
 *
 * Las horas del TAF se pasan a hora argentina (UTC−3, sin horario de verano) con aritmética,
 * no con `toLocaleString` (invariante 1).
 */
import { fenomeno } from "@/lib/metar-simple";
import type { GrupoTaf, Taf } from "@/lib/meteo-plan";
import { windComponents } from "@/lib/aviation";
import type { Pista } from "@/lib/briefing";

export type Cobertura = "FEW" | "SCT" | "BKN" | "OVC" | "VV";

export interface Condiciones {
  /** `null` si el grupo no trae viento. `dirT` null es variable (VRB). */
  viento: { dirT: number | null; kt: number; rafagaKt: number | null; variaEntre: [number, number] | null } | null;
  /** Metros; 10000 = 10 km o más. `null` si no la trae. */
  visibilidadM: number | null;
  cavok: boolean;
  /** "lluvia leve", "tormenta"… */
  tiempo: string[];
  /** Sin tiempo significativo (NSW): en un TAF, que lo de antes terminó. */
  sinTiempo: boolean;
  nubes: { cobertura: Cobertura; ft: number; tipo: "CB" | "TCU" | null }[];
  /** NSC, SKC, CLR, NCD o CAVOK: no hay nubes que importen. */
  sinNubes: boolean;
  tempC: number | null;
  rocioC: number | null;
  qnhHpa: number | null;
}

export type Categoria = "VFR" | "MVFR" | "IFR" | "LIFR";

const grados = (t: string) => (t.startsWith("M") ? -Number(t.slice(1)) : Number(t));

/** Lee los grupos de un METAR o de un período de TAF. Ignora lo que no conoce. */
export function leerGrupos(grupos: string[]): Condiciones {
  const c: Condiciones = { viento: null, visibilidadM: null, cavok: false, tiempo: [], sinTiempo: false, nubes: [], sinNubes: false, tempC: null, rocioC: null, qnhHpa: null };
  for (const g of grupos) {
    let m: RegExpExecArray | null;
    if ((m = /^(VRB|\d{3})(\d{2,3})(?:G(\d{2,3}))?(KT|MPS)$/.exec(g))) {
      const f = m[4] === "MPS" ? 1.94384 : 1;
      c.viento = {
        // El norte se escribe 360; 000 sólo va con la calma.
        dirT: m[1] === "VRB" ? null : Number(m[1]) === 0 ? 360 : Number(m[1]),
        kt: Math.round(Number(m[2]) * f),
        rafagaKt: m[3] ? Math.round(Number(m[3]) * f) : null,
        variaEntre: null,
      };
    } else if ((m = /^(\d{3})V(\d{3})$/.exec(g)) && c.viento) {
      c.viento.variaEntre = [Number(m[1]), Number(m[2])];
    } else if (g === "CAVOK") {
      c.cavok = true;
      c.visibilidadM = 10000;
      c.sinNubes = true;
    } else if ((m = /^(\d{4})(?:NDV)?$/.exec(g)) && c.visibilidadM === null) {
      c.visibilidadM = Number(m[1]) >= 9999 ? 10000 : Number(m[1]);
    } else if ((m = /^P?(\d{1,2})SM$/.exec(g)) && c.visibilidadM === null) {
      c.visibilidadM = Math.min(10000, Math.round(Number(m[1]) * 1609));
    } else if ((m = /^(FEW|SCT|BKN|OVC)(\d{3})(CB|TCU)?$/.exec(g))) {
      c.nubes.push({ cobertura: m[1] as Cobertura, ft: Number(m[2]) * 100, tipo: (m[3] as "CB" | "TCU" | undefined) ?? null });
    } else if ((m = /^VV(\d{3})$/.exec(g))) {
      c.nubes.push({ cobertura: "VV", ft: Number(m[1]) * 100, tipo: null });
    } else if (["NSC", "SKC", "CLR", "NCD"].includes(g)) {
      c.sinNubes = true;
    } else if (g === "NSW") {
      c.sinTiempo = true;
    } else if ((m = /^(M?\d{2})\/(M?\d{2})?$/.exec(g))) {
      c.tempC = grados(m[1]);
      c.rocioC = m[2] ? grados(m[2]) : null;
    } else if ((m = /^Q(\d{4})$/.exec(g))) {
      c.qnhHpa = Number(m[1]);
    } else if ((m = /^A(\d{4})$/.exec(g))) {
      c.qnhHpa = Math.round((Number(m[1]) / 100) * 33.8639);
    } else {
      const f = fenomeno(g);
      if (f) c.tiempo.push(f);
    }
  }
  return c;
}

/** El METAR crudo, sin lo que va después de RMK, TEMPO, BECMG o NOSIG. */
export function leerMetar(crudo: string): Condiciones {
  const cuerpo = crudo.split(/\b(?:RMK|TEMPO|BECMG|NOSIG)\b/)[0].replace(/=\s*$/, "").trim();
  // El encabezado (METAR, la estación, la hora, AUTO) no son grupos de tiempo.
  const grupos = cuerpo.split(/\s+/).filter((g, i) => !(i < 3 && (/^(METAR|SPECI|COR|AUTO)$/.test(g) || /^[A-Z]{4}$/.test(g) || /^\d{6}Z$/.test(g))));
  return leerGrupos(grupos);
}

/** La base de la capa más baja que tapa el cielo (BKN, OVC o el cielo invisible). `null` = sin techo. */
export function techoFt(c: Condiciones): number | null {
  const tapan = c.nubes.filter((n) => n.cobertura === "BKN" || n.cobertura === "OVC" || n.cobertura === "VV").map((n) => n.ft);
  return tapan.length ? Math.min(...tapan) : null;
}

/**
 * La categoría con el criterio de aviationweather.gov (el que trae el METAR): LIFR con techo bajo
 * 500 ft o menos de 1 SM, IFR bajo 1.000 ft o 3 SM, MVFR hasta 3.000 ft o 5 SM. Si no se sabe ni
 * la visibilidad ni el techo, `null`.
 */
export function categoria(c: Condiciones): Categoria | null {
  const techo = techoFt(c);
  const vis = c.visibilidadM;
  const sabeTecho = techo !== null || c.sinNubes || c.nubes.length > 0;
  if (vis === null && !sabeTecho) return null;
  const t = techo ?? Infinity;
  const v = vis ?? Infinity;
  if (t < 500 || v < 1609) return "LIFR";
  if (t < 1000 || v < 4828) return "IFR";
  if (t <= 3000 || v <= 8047) return "MVFR";
  return "VFR";
}

/** Qué quiere decir cada categoría, para el que recién aprende. */
export const SIGNIFICADO: Record<Categoria, string> = {
  VFR: "Techo y visibilidad buenos",
  MVFR: "Techo o visibilidad justos",
  IFR: "Techo o visibilidad bajos",
  LIFR: "Techo o visibilidad muy bajos",
};

const miles = (n: number) => String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ".");

export function textoViento(v: Condiciones["viento"]): string | null {
  if (!v) return null;
  if (v.kt === 0) return "Calma";
  const dir = v.dirT === null ? "Variable" : `${String(v.dirT).padStart(3, "0")}°`;
  return `${dir} ${v.kt} kt${v.rafagaKt && v.rafagaKt > v.kt ? `, ráfagas ${v.rafagaKt}` : ""}`;
}

export function textoVisibilidad(c: Condiciones): string | null {
  if (c.visibilidadM === null) return null;
  if (c.visibilidadM >= 10000) return "10 km o más";
  return c.visibilidadM >= 5000 ? `${String(c.visibilidadM / 1000).replace(".", ",")} km` : `${miles(c.visibilidadM)} m`;
}

const COBERTURA: Record<Cobertura, string> = { FEW: "pocas", SCT: "dispersas", BKN: "nublado", OVC: "cubierto", VV: "cielo invisible" };

/** "Dispersas a 3.000 ft, nublado a 6.000" o "Sin nubes". `null` si el grupo no habla de nubes. */
export function textoNubes(c: Condiciones): string | null {
  if (c.nubes.length) {
    return c.nubes
      .map((n, i) => `${i === 0 ? COBERTURA[n.cobertura][0].toUpperCase() + COBERTURA[n.cobertura].slice(1) : COBERTURA[n.cobertura]}${n.tipo ? ` (${n.tipo === "CB" ? "tormenta" : "cúmulos grandes"})` : ""} a ${miles(n.ft)}${i === 0 ? " ft" : ""}`)
      .join(", ");
  }
  return c.sinNubes ? "Sin nubes bajas" : null;
}

/* ---------------------------------------------------------- las cabeceras */

/** "5" → "05": runways.tsv no trae el cero. */
const cabecera = (x: string) => x.replace(/^(\d)(?!\d)/, "0$1");

/** Cada cabecera con su viento de frente (o de cola) y su cruzado; la que conviene, primero. */
export function cabecerasConViento(pistas: Pista[], viento: NonNullable<Condiciones["viento"]>) {
  if (viento.dirT === null || viento.kt === 0) return [];
  return pistas
    .flatMap((p) => [
      { nombre: cabecera(p.le), rumboT: p.rumboT },
      { nombre: cabecera(p.he), rumboT: (p.rumboT + 180) % 360 },
    ])
    .map((c) => {
      const w = windComponents(c.rumboT, viento.dirT!, viento.kt);
      const r = viento.rafagaKt ? windComponents(c.rumboT, viento.dirT!, viento.rafagaKt) : null;
      return { ...c, frente: w.headwind, cruzado: Math.abs(w.crosswind), lado: w.crosswind >= 0 ? "derecha" : "izquierda", cruzadoRafaga: r ? Math.abs(r.crosswind) : null };
    })
    .sort((a, b) => b.frente - a.frente || a.cruzado - b.cruzado);
}

/* -------------------------------------------------------------------- TAF */

export interface FranjaTaf {
  tipo: GrupoTaf["tipo"];
  /** "Desde", "Cambia", "A ratos", "Probable 30 %" — cómo se lee el grupo. */
  como: string;
  desde: number;
  hasta: number;
  cond: Condiciones;
  /** La categoría de lo que el grupo dice; en un cambio parcial, de lo que cambia. */
  categoria: Categoria | null;
  texto: string;
}

/** Los grupos del TAF como franjas para dibujar, con lo que dice cada una ya leído. */
export function franjasDelTaf(taf: Taf): FranjaTaf[] {
  return taf.grupos.map((g) => {
    const tokens = g.texto.split(/\s+/);
    // Se saca el encabezado del grupo y las temperaturas máxima y mínima.
    const cuerpo = tokens.filter((x) => !/^(FM\d{6}|BECMG|TEMPO|PROB\d{2}|\d{4}\/\d{4}|T[XN]M?\d{2}\/\d{4}Z)$/.test(x));
    const prob = /^PROB(\d{2})/.exec(g.texto)?.[1];
    const como =
      g.tipo === "BASE" || g.tipo === "FM" ? "Desde" : g.tipo === "BECMG" ? "Cambia" : g.tipo === "TEMPO" ? "A ratos" : `Probable ${Number(prob)} %${/TEMPO/.test(g.texto) ? ", a ratos" : ""}`;
    const cond = leerGrupos(cuerpo);
    return { tipo: g.tipo, como, desde: g.desde, hasta: g.hasta, cond, categoria: categoria(cond), texto: g.texto };
  });
}

/* ------------------------------------------------------------- las horas */

const DIAS = ["dom", "lun", "mar", "mié", "jue", "vie", "sáb"];

/** "dom 29 15:00" en hora argentina. */
export function horaArgentina(ms: number): string {
  const d = new Date(ms - 3 * 3600_000);
  return `${DIAS[d.getUTCDay()]} ${d.getUTCDate()} ${String(d.getUTCHours()).padStart(2, "0")}:${String(d.getUTCMinutes()).padStart(2, "0")}`;
}

/** "15:00" en hora argentina. */
export function relojArgentina(ms: number): string {
  return horaArgentina(ms).split(" ")[2];
}

/** El día argentino de un instante, para agrupar ("dom 29"). */
export function diaArgentina(ms: number): string {
  return horaArgentina(ms).split(" ").slice(0, 2).join(" ");
}
