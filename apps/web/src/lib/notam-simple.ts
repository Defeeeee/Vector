/**
 * Un NOTAM en palabras simples (3.60.0): "RWY 05/23 CLSD WIP MAINT 02,04 AND 11 0430-0830" →
 * "Pista 05/23 cerrada por obras de mantenimiento · los días 2, 4 y 11, de 01:30 a 05:30 (hora
 * argentina)". La "versión en español" de ANAC es la misma tira de abreviaturas, y el alumno no
 * las lee.
 *
 * **Por reglas, no con un modelo**: un NOTAM es un dato de seguridad, y una frase inventada es peor
 * que ninguna. Cada regla reconoce una forma que se ve en los NOTAM argentinos (la descarga del país
 * del 2026-11-29, 202 NOTAM, en `notam-simple.test.ts`); **lo que no reconoce devuelve `null`** y la
 * pantalla muestra sólo el original (invariante 2). El original se muestra siempre, al lado.
 *
 * Las horas de un NOTAM son UTC; acá se pasan a la hora argentina (UTC−3, sin horario de verano)
 * cuando no cambia el día. Si cambiaría (un rango que empieza antes de las 03:00 UTC con fechas
 * puestas), se dejan en UTC y se dice. Es aritmética, no `toLocaleString` (invariante 1).
 */

export type TipoNotam =
  | "cierre"
  | "pista"
  | "rodaje"
  | "obstaculo"
  | "luces"
  | "radioayuda"
  | "meteo"
  | "combustible"
  | "horario"
  | "bomberos"
  | "actividad"
  | "carta"
  | "contacto"
  | "aip";

export interface NotamSimple {
  tipo: TipoNotam;
  /** La frase principal: "Pista 05/23 cerrada". */
  titulo: string;
  /** Lo que la completa, en el orden en que se lee. */
  detalle: string[];
  /** El horario en hora argentina, si se pudo leer. */
  horario: string | null;
  /** Tiene días u horarios que no se pudieron leer: la pantalla manda a mirar el original. */
  horarioSinLeer: boolean;
  /**
   * Le importa a un avión liviano en VFR (un cierre, un obstáculo, una zona activa, el
   * combustible). Las correcciones de cartas IFR, el AIP, teléfonos y bomberos, no: se muestran
   * igual, más tenues.
   */
  relevante: boolean;
}

// ---------------------------------------------------------------- horarios

const DIAS: Record<string, string> = {
  MON: "lunes",
  TUE: "martes",
  WED: "miércoles",
  THU: "jueves",
  FRI: "viernes",
  SAT: "sábado",
  SUN: "domingo",
};
const DIA = "(?:MON|TUE|WED|THU|FRI|SAT|SUN)";

function minutos(hhmm: string): number | null {
  if (!/^\d{4}$/.test(hhmm)) return null;
  const h = Number(hhmm.slice(0, 2));
  const m = Number(hhmm.slice(2));
  if (h > 24 || m > 59 || (h === 24 && m > 0)) return null;
  return h * 60 + m;
}

const dosCifras = (n: number) => String(n).padStart(2, "0");
const reloj = (min: number) => `${dosCifras(Math.floor(min / 60) % 24)}:${dosCifras(min % 60)}`;
const aArgentina = (utc: number) => (((utc - 180) % 1440) + 1440) % 1440;

/** "y" entre los dos últimos: ["a","b","c"] → "a, b y c". */
export function enumerar(xs: string[]): string {
  if (xs.length <= 1) return xs.join("");
  return `${xs.slice(0, -1).join(", ")} y ${xs[xs.length - 1]}`;
}

/** Un rango "1000-2200" en hora argentina, o null si no es un rango. "SS" es la puesta del sol. */
function rangoArgentina(desde: string, hasta: string): string | null {
  const a = minutos(desde);
  if (a === null) return null;
  if (hasta === "SS") return `de ${reloj(aArgentina(a))} a la puesta del sol`;
  const b = minutos(hasta);
  if (b === null) return null;
  const aa = aArgentina(a);
  const bb = aArgentina(b === 1439 ? 1440 : b);
  return `de ${reloj(aa)} a ${reloj(bb)}${bb <= aa ? " del día siguiente" : ""}`;
}

function listaDeRangos(texto: string): string | null {
  const rangos = [...texto.matchAll(/(\d{4})-(\d{4}|SS)/g)].map((m) => rangoArgentina(m[1], m[2]));
  if (rangos.length === 0 || rangos.some((r) => r === null)) return null;
  return enumerar(rangos as string[]);
}

/** "SUN MON WED AND FRI" → "domingo, lunes, miércoles y viernes"; "MON-FRI" → "de lunes a viernes". */
function diasDeLaSemana(texto: string): string {
  const rango = new RegExp(`^(${DIA})-(${DIA})$`).exec(texto.trim());
  if (rango && !/AND/.test(texto)) return `de ${DIAS[rango[1]]} a ${DIAS[rango[2]]}`;
  return enumerar([...texto.matchAll(new RegExp(DIA, "g"))].map((m) => DIAS[m[0]]));
}

/**
 * El horario de un NOTAM en hora argentina, o null si no tiene una forma conocida. Lee el final del
 * texto, que es donde va (campo D del NOTAM, pegado al E en lo que publica ANAC).
 */
export function horarioSimple(t: string): string | null {
  if (/\bH24\b/.test(t)) return "Las 24 horas.";

  const semanaSol = new RegExp(`((?:${DIA}(?:[- ,]+|\\s+AND\\s+))*${DIA})\\s+SR-SS\\s*$`).exec(t);
  if (semanaSol) return `${mayuscula(diasDeLaSemana(semanaSol[1]))}, de sol a sol.`;
  if (/\bSR-SS\b/.test(t)) return /\bDLY\b/.test(t) || /SR-SS\s*$/.test(t) ? "Todos los días, de sol a sol." : null;

  const diario = /\bDLY\s+((?:\d{4}-(?:\d{4}|SS)[ ,]*(?:AND\s+|Y\s+)?)+)\s*$/.exec(t);
  if (diario) {
    const r = listaDeRangos(diario[1]);
    return r ? `Todos los días, ${r} (hora argentina).` : null;
  }

  // "SUN MON WED AND FRI 1000-2359 TUE THU AND SAT 0800-2359"
  const grupoSemana = new RegExp(`((?:${DIA}(?:[ ,]+|\\s+AND\\s+))*${DIA})\\s+((?:\\d{4}-\\d{4}\\s*)+)`, "g");
  const grupos = [...t.matchAll(grupoSemana)];
  if (grupos.length > 0) {
    const partes = grupos.map((g) => {
      const r = listaDeRangos(g[2]);
      return r ? `${diasDeLaSemana(g[1])}, ${r}` : null;
    });
    if (partes.every(Boolean)) return `${mayuscula(partes.join("; "))} (hora argentina).`;
    return null;
  }

  // Días del mes sin el mes: "02,04,11,16,18,23 AND 30 0430-0830". Una sola tanda de días.
  const fechas = /(?<![\dA-Z])((?:\d{1,2}(?:\s*,\s*|\s+AND\s+|\s+Y\s+))*\d{1,2})\s+(\d{4})-(\d{4})\s*$/.exec(t);
  // Sin `\b`: "1200-230009" (un error de tipeo de la oficina) también cuenta como otra tanda.
  const rangos = t.match(/\d{4}-\d{4}/g)?.length ?? 0;
  if (fechas && rangos === 1 && !/\b(?:JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)\b/.test(t)) {
    const dias = [...fechas[1].matchAll(/\d{1,2}/g)].map((m) => Number(m[0]));
    if (dias.some((d) => d < 1 || d > 31)) return null;
    const a = minutos(fechas[2]);
    const b = minutos(fechas[3]);
    if (a === null || b === null) return null;
    const lista = enumerar(dias.map(String));
    // Si empieza antes de las 03:00 UTC, en Argentina es el día anterior: no se mueve la fecha a mano.
    if (a < 180 || b <= a) return `Los días ${lista}, de ${reloj(a)} a ${reloj(b)} UTC.`;
    return `Los días ${lista}, ${rangoArgentina(fechas[2], fechas[3])} (hora argentina).`;
  }

  return null;
}

const TIENE_HORARIO = /\b\d{4}-(?:\d{4}|SS)\b|\bSR-SS\b|\bH24\b/;

// ---------------------------------------------------------------- textos

function mayuscula(s: string): string {
  return s ? s[0].toUpperCase() + s.slice(1) : s;
}

const MINUSCULAS = new Set(["DE", "DEL", "LA", "LAS", "LOS", "EL", "Y", "A"]);
const SIGLAS = new Set(["LAD", "SAR", "SAD", "CTR", "TMA", "ATZ", "AD"]);
/** Las palabras que más aparecen sin su tilde (los NOTAM van en mayúsculas, sin acentos). */
const CON_TILDE: Record<string, string> = {
  RIO: "Río",
  RIOS: "Ríos",
  CORDOBA: "Córdoba",
  NEUQUEN: "Neuquén",
  TUCUMAN: "Tucumán",
  JUAREZ: "Juárez",
  CONCEPCION: "Concepción",
  AUTODROMO: "Autódromo",
  AERODROMO: "Aeródromo",
  EXALTACION: "Exaltación",
  GOMEZ: "Gómez",
  CANADA: "Cañada",
  LEON: "León",
  JOSE: "José",
  AREA: "Área",
  MARTIN: "Martín",
  BOLIVAR: "Bolívar",
  PARANA: "Paraná",
  ENTRE: "Entre",
};

/** "CLUB DE PLANEADORES SANTA ROSA" → "Club de Planeadores Santa Rosa". */
export function nombrePropio(s: string): string {
  return s
    .trim()
    .toLowerCase()
    .split(/\s+/)
    .map((p, i) => {
      const P = p.toUpperCase();
      if (SIGLAS.has(P)) return P;
      if (CON_TILDE[P]) return CON_TILDE[P];
      if (i > 0 && MINUSCULAS.has(P)) return p;
      return p.replace(/(^|[/(-])(\p{L})/gu, (_, a, b) => a + b.toUpperCase());
    })
    .join(" ");
}

const EXCEPCIONES: [RegExp, string][] = [
  [/\bSAN\b/, "sanitarios"],
  [/\bHUM\b/, "humanitarios"],
  [/\bSAR\b/, "de búsqueda y salvamento"],
  [/\b(?:STATE|STS|ESTADO)\b/, "de Estado"],
  [/\bFIREFIGHTING\b/, "de lucha contra incendios"],
  [/\bSKED\b/, "regulares"],
];

/** "EXC SAN, HUM AND STATE FLT" → "salvo vuelos sanitarios, humanitarios y de Estado". */
function excepcion(t: string): string | null {
  const m = /\bEXC\b([^.]*)/.exec(t);
  if (!m) return null;
  const quienes = EXCEPCIONES.filter(([re]) => re.test(m[1])).map(([, x]) => x);
  return quienes.length ? `Salvo vuelos ${enumerar(quienes)}.` : "Con excepciones: mirá el original.";
}

function motivo(t: string): string {
  if (/\bWIP\b/.test(t) && /\bMAINT\b/.test(t)) return " por obras de mantenimiento";
  if (/\bWIP\b/.test(t)) return " por obras";
  if (/\bMAINT\b/.test(t)) return " por mantenimiento";
  return "";
}

/** "127.60HZ", "127,70 MHZ", "127, 80 MHZ" → "127.60 MHz". */
function frecuencia(t: string): string | null {
  const mhz = /\b(\d{3})\s*[.,]\s*(\d{1,3})\s*M?HZ\b/.exec(t);
  if (mhz) return `${mhz[1]}.${mhz[2].padEnd(2, "0")} MHz`;
  const khz = /\b(\d{3,4})\s*KHZ\b/.exec(t);
  return khz ? `${khz[1]} kHz` : null;
}

/** "TWY D AND RWY 11/29" → "la calle D y la pista 11/29". */
function lugaresDeRodaje(s: string): string {
  return s
    .replace(/\bTWY\s+([A-Z0-9]+)/g, "la calle $1")
    .replace(/\bRWY\s+(\d{2}[LRC]?(?:\/\d{2}[LRC]?)?)/g, "la pista $1")
    .replace(/\bAPN\s+COMMERCIAL\b|\bCOMMERCIAL\s+APN\b/g, "la plataforma comercial")
    .replace(/\bAPN\b/g, "la plataforma")
    .replace(/\s+AND\s+/g, " y ")
    .trim();
}

/** "F) GND G) FL120", "GND-FL130", "GND 500FT AGL" → "desde el suelo hasta FL120". */
function limitesVerticales(t: string): string | null {
  const nivel = (s: string): string | null => {
    const x = s.trim();
    if (/^(GND|SFC)$/.test(x)) return "el suelo";
    if (/^UNL$/.test(x)) return "sin límite";
    const fl = /^FL\s?(\d{2,3})$/.exec(x);
    if (fl) return `FL${fl[1].padStart(3, "0")}`;
    const ft = /^(\d[\d.]*)\s?FT(?:\s+(AGL|AMSL))?$/.exec(x);
    if (ft) return `${ft[1]} ft${ft[2] === "AGL" ? " sobre el terreno" : ft[2] === "AMSL" ? " sobre el nivel del mar" : ""}`;
    return null;
  };
  const NIVEL = "(?:GND|SFC|UNL|FL\\s?\\d{2,3}|\\d[\\d.]*\\s?FT(?:\\s+(?:AGL|AMSL))?)";
  const fg = new RegExp(`F\\)\\s*(${NIVEL})\\s*G\\)\\s*(${NIVEL})`).exec(t);
  const suelto = fg ?? new RegExp(`(?:^|[\\s,.])(${NIVEL})\\s*[-\\s]\\s*(${NIVEL})(?=\\s|$|[,.])`).exec(t);
  if (!suelto) return null;
  const a = nivel(suelto[1]);
  const b = nivel(suelto[2]);
  if (!a || !b || a === b) return null;
  return `Desde ${a} hasta ${b}.`;
}

/** "PJE WILL TAKE PLACE IN AD ESPERANZA -SANTA FE- COORD …" → "Esperanza (Santa Fe)". */
function lugarDeActividad(t: string): string | null {
  const FIN = "\\s*(?:-\\s*([A-Z ]+?)\\s*-|\\bCOORD\\b|\\bAFFECTS?\\b|\\bWITH CENTER\\b|\\bSECT\\b|,|\\.|$)";
  const m =
    new RegExp(`\\b(?:WILL TAKE PLACE|SE REALIZARA|TEMPO|TEMPORAL|ACT)\\s+(?:IN|EN)\\s+(?:AD\\s+)?(?!THE\\b)([A-Z][A-Z0-9 ./]+?)${FIN}`).exec(t) ??
    new RegExp(`\\b(?:IN|EN)\\s+(?:AD\\s+)?(?!THE\\b)([A-Z][A-Z0-9 ./]+?)${FIN}`).exec(t);
  if (!m) return null;
  const lugar = m[1].replace(/\b(?:SECT\s+\d+\s+OF|SECT\s+DELIMITED\s+BY)\b/g, "").trim();
  if (!lugar || /^(?:THE PROVINCES|SECT)\b/.test(lugar)) return null;
  const provincia = m[2]?.trim().replace(/^PCIA\s+/, "");
  return provincia ? `${nombrePropio(lugar)} (${nombrePropio(provincia)})` : nombrePropio(lugar);
}

// ---------------------------------------------------------------- reglas

type Regla = (t: string) => Omit<NotamSimple, "horario" | "horarioSinLeer"> | null;

const fueraDeServicio = /\bU\/S\b/;
const PISTA = "(\\d{2}[LRC]?(?:\\/\\d{2}[LRC]?)?)";

const REGLAS: Regla[] = [
  // Correcciones de cartas IFR y del AIP: primero, porque nombran pistas y procedimientos.
  (t) =>
    /\b(?:WHERE IT (?:SAYS?|READS?)|DONDE DICE)/.test(t) && /\b(?:IAC|SID|STAR|ILS|RNP|CHARTS?|PROFILE|CODING)\b/.test(t)
      ? { tipo: "carta", titulo: "Corrige una carta de procedimientos por instrumentos", detalle: ["No cambia nada en el aeródromo: es una errata de la carta IFR."], relevante: false }
      : null,
  (t) =>
    /\bCNL\s+CHART\b|\bIAC\b.*\b(?:NOT AVBL|CNL)\b|\bCHARTS?\b.*\bCNL\b/.test(t)
      ? { tipo: "carta", titulo: "Una carta de aproximación por instrumentos no se puede usar", detalle: [], relevante: false }
      : null,
  (t) =>
    /^(?:CHECK LIST|TRIGGER NOTAM|NOTICE TO ALL)|\bMODIFIES (?:AIP|AMDT)\b|^(?:IN|EN) (?:AIP|ENR)\b|^DUE TO SUP AIP\b/.test(t)
      ? { tipo: "aip", titulo: "Cambio o aviso sobre una publicación del AIP", detalle: [], relevante: false }
      : null,

  // Cierres
  (t) => {
    if (!/^AD\b[^.]*?\bCLSD\b/.test(t) || /\bRWY\b|\bTWY\b|\bAPN\b/.test(t)) return null;
    const exc = excepcion(t);
    return { tipo: "cierre", titulo: "Aeródromo cerrado", detalle: exc ? [exc] : [], relevante: true };
  },
  (t) =>
    /\bAD NOT AVBL (?:AS|FOR) ALTN\b/.test(t)
      ? { tipo: "cierre", titulo: "No se puede elegir como alternativa", detalle: [excepcion(t)].filter((x): x is string => !!x), relevante: true }
      : null,
  (t) => {
    const m = /\bTWY\s+([A-Z0-9]+)(?:\s+BTN\s+(.+?))?\s+CLSD\b/.exec(t);
    if (!m) return null;
    return {
      tipo: "rodaje",
      titulo: `Calle de rodaje ${m[1]} cerrada${motivo(t)}`,
      detalle: m[2] ? [`Entre ${lugaresDeRodaje(m[2])}.`] : [],
      relevante: true,
    };
  },
  (t) => {
    const m = new RegExp(`\\bRWY\\s+${PISTA}\\s+CLSD\\b`).exec(t);
    if (!m) return null;
    const exc = excepcion(t);
    return { tipo: "pista", titulo: `Pista ${m[1]} cerrada${motivo(t)}`, detalle: exc ? [exc] : [], relevante: true };
  },
  (t) => {
    const m = new RegExp(`\\bRWY\\s+${PISTA}\\s+LTD\\s+ONLY\\s+TO\\s+TAX\\b`).exec(t);
    return m ? { tipo: "pista", titulo: `La pista ${m[1]} sólo se puede usar para rodar${motivo(t)}`, detalle: [], relevante: true } : null;
  },
  (t) => {
    const m = /\bDTHR\s+(\d{2}[LRC]?)\s+(?:MOV\s+)?(\d+)\s?M\s+RWY\s+AVBL\s+(\d+)\s?M\b/.exec(t);
    return m
      ? { tipo: "pista", titulo: `Umbral de la ${m[1]} desplazado ${m[2]} m`, detalle: [`Quedan ${m[3]} m de pista disponibles.`], relevante: true }
      : null;
  },
  (t) => {
    const m = /\bRWY\s+(\d{2}[LRC]?)\b.*\bSLIPPERY WHEN WET\b/.exec(t);
    if (!m) return null;
    const tramo = /PROGR\.?\s*(\d\+\d{3})\s+TO\s+PROGR\.?\s*(\d\+\d{3})/.exec(t);
    return {
      tipo: "pista",
      titulo: `Pista ${m[1]} resbaladiza cuando está mojada`,
      detalle: tramo ? [`Entre las progresivas ${tramo[1]} y ${tramo[2]}.`] : [],
      relevante: true,
    };
  },
  (t) => {
    const m = /\bACFT\s+STAND\s+(?:PSN\s+)?(.+?)\s+CLSD\b/.exec(t);
    if (!m) return null;
    const varios = /\s+AND\s+|,/.test(m[1]);
    const cuales = m[1].replace(/\s+AND\s+/g, " y ");
    return { tipo: "rodaje", titulo: `${varios ? "Puestos" : "Puesto"} de estacionamiento ${cuales} ${varios ? "cerrados" : "cerrado"}${motivo(t)}`, detalle: [], relevante: true };
  },
  (t) => (/\bMOV AREA CLSD\b/.test(t) ? { tipo: "rodaje", titulo: `Área de movimiento cerrada${motivo(t)}`, detalle: [], relevante: true } : null),
  (t) =>
    /\bAPN\b.*\bLTD\b/.test(t)
      ? { tipo: "rodaje", titulo: "Plataforma limitada", detalle: /SATURATION/.test(t) ? ["Por saturación."] : [], relevante: true }
      : null,

  // Luces
  (t) => {
    if (!fueraDeServicio.test(t) || !/\b(?:LGT|REDL|PAPI|ALS)\b/.test(t)) return null;
    let que: string | null = null;
    let m: RegExpExecArray | null;
    if ((m = new RegExp(`\\bREDL\\s+(?:RWY\\s+)?${PISTA}`).exec(t))) que = `Luces de borde de la pista ${m[1]}`;
    else if ((m = /\bTWY\s+([A-Z0-9]+)\s+EDGE\s+LGT\b/.exec(t))) que = `Luces de borde de la calle ${m[1]}`;
    else if ((m = /\bSEQUENCED\s+FLG\s+LGT\s+RWY\s+(\d{2}[LRC]?)/.exec(t))) que = `Luces de destellos en secuencia de la ${m[1]}`;
    else if ((m = /\bRWY\s+(\d{2}[LRC]?)\s+END\s+ID\s+LGT\b/.exec(t))) que = `Luces de fin de pista de la ${m[1]}`;
    else if ((m = new RegExp(`\\bRWY\\s+${PISTA}\\s+LGT\\s+IDENT\\b`).exec(t))) que = `Luces de identificación de la pista ${m[1]}`;
    else if ((m = /\bPAPI\s+(?:RWY\s+)?(\d{2}[LRC]?)/.exec(t))) que = `PAPI de la ${m[1]}`;
    else if (/\bLDG\s+AREA\s+LGT\b/.test(t)) que = "Luces del área de aterrizaje";
    else if (/\bALS\b/.test(t)) que = "Luces de aproximación";
    if (!que) return null;
    return { tipo: "luces", titulo: `${que} fuera de servicio${motivo(t)}`, detalle: [], relevante: true };
  },

  // Radioayudas y comunicaciones
  (t) => {
    if (!fueraDeServicio.test(t)) return null;
    const atis = /\bATIS\b/.test(t);
    const m = /\b(ILS\/LOC|ILS\s+GP|ILS|LOC|GP|VOR\/DME|VOR|DME|NDB)\b/.exec(t);
    if (!atis && !m) return null;
    if (/\bTEL\b/.test(t)) return null;
    const NOMBRES: Record<string, string> = {
      "ILS/LOC": "El localizador del ILS",
      "ILS GP": "La senda de planeo del ILS",
      ILS: "El ILS",
      LOC: "El localizador",
      GP: "La senda de planeo",
      "VOR/DME": "El VOR/DME",
      VOR: "El VOR",
      DME: "El DME",
      NDB: "El NDB",
    };
    const tipo = atis ? "ATIS" : m![1].replace(/\s+/g, " ");
    const nombre = atis ? "El ATIS" : NOMBRES[tipo];
    const ident = !atis && /^(?:VOR|NDB)/.test(tipo) ? /\b(?:VOR\/DME|VOR|NDB)\s+(?!FREQ\b|CH\b)([A-Z]{2,3})\b/.exec(t)?.[1] ?? null : null;
    const canal = /\bCH\s?(\d{1,3}[XY])\b/.exec(t)?.[1] ?? null;
    const pista = /\bRWY\s+(\d{2}[LRC]?)\b/.exec(t)?.[1] ?? null;
    const f = frecuencia(t);
    const datos = [ident, f, canal ? `canal ${canal}` : null].filter(Boolean).join(", ");
    return {
      tipo: "radioayuda",
      titulo: `${nombre}${pista ? ` de la ${pista}` : ""}${datos ? ` (${datos})` : ""} fuera de servicio`,
      detalle: [],
      // Un VFR navega con VOR, NDB y DME y escucha el ATIS; el ILS es de los IFR.
      relevante: atis || /^(?:VOR|DME|NDB)/.test(tipo),
    };
  },

  // Meteorología
  (t) => {
    if (!fueraDeServicio.test(t)) return null;
    let que: string | null = null;
    const pista = /\bRWY\s?(\d{2}[LRC]?)\b/.exec(t)?.[1];
    if (/\bTRANSMISS?OMETER\b|\bTRANSMISOMETRO\b/.test(t)) que = `El medidor de visibilidad (RVR)${pista ? ` de la ${pista}` : ""}`;
    else if (/\bAN[EO]MOMETER\b|\bANEMOMETRO\b/.test(t)) que = "El anemómetro (el que mide el viento)";
    else if (/\bCEILING MEASUREMENT\b/.test(t)) que = `El medidor de techo de nubes${pista ? ` de la ${pista}` : ""}`;
    return que ? { tipo: "meteo", titulo: `${que} fuera de servicio`, detalle: [], relevante: true } : null;
  },

  (t) =>
    /^MET\b.*\bNOT PROVIDED\b/.test(t)
      ? { tipo: "meteo", titulo: "Sin vigilancia meteorológica de la oficina", detalle: ["Se coordina con otra: mirá el original."], relevante: false }
      : null,

  // Obstáculos
  (t) => {
    if (!/^OBST\b/.test(t)) return null;
    const QUE: [RegExp, string][] = [
      [/\bMOBILE CRANE\b/, "una grúa móvil"],
      [/\bCRANE\b|\bGRUA\b/, "una grúa"],
      [/\bANTENNA\b|\bANTENA\b/, "una antena"],
      [/\bBUILDING\b|\bEDIFICIO\b/, "un edificio"],
      [/\bTOWER\b|\bTORRE\b/, "una torre"],
      [/\bGROVE\b|\bTREES?\b/, "árboles"],
      [/\bPOLE\b|\bPOSTE\b/, "un poste"],
    ];
    const que = QUE.find(([re]) => re.test(t))?.[1] ?? "un obstáculo";
    const superficie = /\b(?:PENALIZES|AFFECTS|PENALIZA)\b.*\b(?:SFC|SUPERFICIE)\b/.test(t);
    const alto = /\bHGT\s+(\d+(?:[.,]\d+)?)\s?M\b/.exec(t)?.[1] ?? (superficie ? null : /\s(\d+(?:[.,]\d+)?)\s?M\s*$/.exec(t)?.[1] ?? null);
    const elev = /\bELEV\s+(\d+)\s?M\s+AMSL\b/.exec(t)?.[1] ?? null;
    const titulo = `Obstáculo: ${que}${alto ? ` de ${alto.replace(".", ",")} m de alto` : elev ? ` con la punta a ${elev} m sobre el nivel del mar` : ""}`;
    const detalle: string[] = [];
    if (/\bLGT\b/.test(t)) detalle.push("Tiene luz.");
    if (superficie) detalle.push("Perfora una superficie de protección del aeródromo.");
    detalle.push("La posición exacta está en el original.");
    return { tipo: "obstaculo", titulo, detalle, relevante: true };
  },

  // Combustible
  (t) => {
    const m = /\b(JET A-?1|AVGAS|100LL|FUEL)\s+(?:NO|NOT)\s+AVBL\b/.exec(t);
    if (!m) return null;
    const que = m[1] === "FUEL" ? "combustible" : m[1].replace("JET A1", "JET A-1");
    return { tipo: "combustible", titulo: `Sin ${que}`, detalle: [], relevante: true };
  },
  (t) => {
    if (!/^FUEL\b/.test(t)) return null;
    const anticipacion = /(\d+)\s?HR?\s+(?:BFR|COOR)/.exec(t)?.[1];
    const detalle: string[] = [];
    if (/\bLTD\b/.test(t)) detalle.push("Limitado: no es para todos los vuelos.");
    if (/\bO\/R\b/.test(t)) detalle.push(`A pedido${anticipacion ? `, con ${anticipacion} h de anticipación` : ""}.`);
    const exc = excepcion(t);
    if (exc) detalle.push(exc);
    const titulo = /\bHR SER\b/.test(t) ? "Horario del combustible" : /\bLTD\b/.test(t) ? "Combustible limitado" : /\bO\/R\b/.test(t) ? "Combustible sólo a pedido" : null;
    return titulo ? { tipo: "combustible", titulo, detalle, relevante: true } : null;
  },

  // Horarios de servicio
  (t) => {
    const m = /^(AD|TWR|ARO|AIS|MET|OMA[A-Z ]*?|GND MOV CTL)\s+HR\s+SER\b/.exec(t);
    if (!m) return null;
    const QUIEN: Record<string, string> = {
      AD: "Horario del aeródromo",
      TWR: "Horario de la torre",
      ARO: "Horario de la oficina ARO",
      AIS: "Horario de la oficina AIS",
      MET: "Horario de la oficina meteorológica",
      "GND MOV CTL": "Horario del control de plataforma",
    };
    const quien = QUIEN[m[1]] ?? "Horario de la oficina meteorológica";
    const detalle: string[] = [];
    if (/\bREST\b.*\bO\/R\b/.test(t)) detalle.push("Fuera de ese horario, a pedido.");
    else if (/\bREST\b.*\bCLSD\b/.test(t)) detalle.push("El resto, cerrado.");
    if (/\bONLY\b.*\b(?:SAN|HUM|SAR)\b|\bOLNY\b/.test(t)) detalle.push("A pedido sólo para vuelos sanitarios, humanitarios y de búsqueda y salvamento.");
    return { tipo: "horario", titulo: quien, detalle, relevante: m[1] === "AD" || m[1] === "TWR" };
  },
  (t) => (/^TWR\s+CLSD\b/.test(t) ? { tipo: "horario", titulo: "Torre cerrada", detalle: [], relevante: true } : null),

  // Bomberos
  (t) => {
    const m = /\bRFFS\s+(?:DOWNGRADED|CHANGED)\s+TO\s+CAT\s+(\d+)/.exec(t);
    if (m) return { tipo: "bomberos", titulo: `Servicio de bomberos en categoría ${m[1]}`, detalle: [], relevante: false };
    return /\bRFFS\s+U\/S\b/.test(t) ? { tipo: "bomberos", titulo: "Sin servicio de bomberos", detalle: [], relevante: false } : null;
  },

  // Actividades en una zona
  (t) => {
    const ACT: [RegExp, string][] = [
      [/\bPJE\b/, "Lanzamiento de paracaidistas"],
      [/\bGLD\s+FLT\b/, "Vuelos de planeadores"],
      [/\bPARAGLIDING\b/, "Vuelos de parapente"],
      [/\bUA\s+FLT\b|\bFLT\s+UA\b/, "Vuelos de drones"],
      [/\bFIREWORKS\b|\bFUEGOS ARTIFICIALES\b/, "Fuegos artificiales"],
      [/\bANTI HAIL\b/, "Zona restringida por la campaña antigranizo"],
      [/\bEXER\b.*\bARMAS\b/, "Zona restringida por ejercicios de tiro"],
      [/\bRESTRICTED AREA\b|\bAREA RESTRINGIDA\b|^E?\)?\s*SA[RD]\s+\d+\b/, "Zona restringida activa"],
    ];
    const act = ACT.find(([re]) => re.test(t))?.[1];
    if (!act) return null;
    const militar = /\bMIL\b/.test(t) && act.startsWith("Zona restringida activa") ? " (militar)" : "";
    const sar = /^E?\)?\s*(SA[RD]\s+\d+)\s+(.+?)\s+(?:SECT\s+([IV]+)\s+)?ACT\b/.exec(t);
    const lugar = sar ? `${sar[1]} ${nombrePropio(sar[2])}${sar[3] ? ` sector ${sar[3]}` : ""}` : lugarDeActividad(t);
    const radio = /\bRDO\s+(?:DE\s+)?(\d+(?:[.,]\d+)?)\s?(NM|M)\b/.exec(t);
    const detalle: string[] = [];
    if (lugar) detalle.push(`En ${lugar}${radio ? `, en un radio de ${radio[1].replace(".", ",")} ${radio[2] === "NM" ? "NM" : "m"}` : ""}.`);
    const vertical = limitesVerticales(t);
    if (vertical) detalle.push(vertical);
    if (/\bNO(?:T)? AFFECTS? CONTROLLED AIRSPACE\b|\bNO AFECTA ESPACIO AEREO CONTROLADO\b/.test(t)) detalle.push("No afecta espacio aéreo controlado.");
    if (/\bOVERFLIGHT\b.*\b(?:ONLY WITH AUTH|PREVIOUS AUTH)\b/.test(t)) detalle.push("Para pasar por arriba hace falta autorización del control.");
    if (/\bCIRCUITOS? DE (?:TRANSITO|TFC)\b/.test(t)) detalle.push("Afecta el circuito de tránsito de un aeródromo cercano.");
    detalle.push("La zona exacta está en el original.");
    return { tipo: "actividad", titulo: `${act}${militar}`, detalle, relevante: true };
  },

  // Vigilancia ATS
  (t) =>
    /\bSURVEILL?A?N?CE\b.*\bNOT PROVIDED\b/.test(t)
      ? { tipo: "aip", titulo: "Sin vigilancia radar en una parte de la FIR", detalle: [], relevante: false }
      : null,

  // Contactos y teléfonos
  (t) =>
    /\bTEL\b.*\bU\/S\b/.test(t)
      ? { tipo: "contacto", titulo: "Un teléfono del aeródromo no anda", detalle: ["El alternativo está en el original."], relevante: false }
      : null,
  (t) =>
    /\b(?:HANDLING|COOR)\b/.test(t) && /\(A\)|\bTEL\b|\bMAIL\b|\bEMAIL\b/.test(t)
      ? { tipo: "contacto", titulo: /\bPRIOR PERMISSION\b|\bPPR\b/.test(t) ? "Hace falta permiso previo para operar" : "Cómo coordinar con el aeródromo", detalle: ["El teléfono o el mail está en el original."], relevante: /\bPRIOR PERMISSION\b|\bGA\b/.test(t) }
      : null,
];

/** Lo que se le saca al texto antes de leerlo: etiquetas, espacios y el "E)" del campo. */
function normalizar(texto: string): string {
  return texto
    .replace(/<\/?[^>]+(>|$)/g, " ")
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toUpperCase()
    .replace(/\s+/g, " ")
    .replace(/^E\)\s*/, "")
    .trim();
}

/**
 * El NOTAM en palabras simples, o `null` si no se reconoce. Conviene pasarle el texto en inglés
 * (el que escribe la oficina NOTAM: la "versión en español" de ANAC a veces la corta), pero también
 * lee las formas en castellano más comunes.
 */
export function notamSimple(texto: string): NotamSimple | null {
  const t = normalizar(texto);
  if (!t) return null;
  for (const regla of REGLAS) {
    const r = regla(t);
    if (r) {
      const horario = horarioSimple(t);
      return { ...r, horario, horarioSinLeer: !horario && TIENE_HORARIO.test(t) };
    }
  }
  return null;
}

// ---------------------------------------------------------------- el orden

const ORDEN: Record<NotamSimple["tipo"], number> = {
  cierre: 0,
  pista: 0,
  actividad: 1,
  rodaje: 2,
  combustible: 2,
  luces: 3,
  radioayuda: 3,
  meteo: 3,
  horario: 4,
  obstaculo: 5,
  contacto: 6,
  bomberos: 6,
  carta: 7,
  aip: 7,
};

/**
 * Lo que le importa a un VFR primero, y los cierres antes que los obstáculos permanentes. Lo que
 * no se reconoce va entre lo relevante y lo que no (no se sabe qué es: no se lo esconde abajo).
 */
export function relevantesPrimero<T>(lista: T[], texto: (x: T) => string): T[] {
  const peso = (x: T) => {
    const n: NotamSimple | null = notamSimple(texto(x));
    if (!n) return 5.5;
    return n.relevante ? ORDEN[n.tipo] : 10 + ORDEN[n.tipo];
  };
  return lista
    .map((x, i) => ({ x, i, p: peso(x) }))
    .sort((a, b) => a.p - b.p || a.i - b.i)
    .map((e) => e.x);
}
