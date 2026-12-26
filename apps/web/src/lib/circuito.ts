import fs from "node:fs";
import path from "node:path";

/**
 * **El circuito de tránsito de un aeródromo** (app 0.15): de qué lado se vuela para cada cabecera y a qué
 * altura, leído de lo que publican el AIP y MADHEL.
 *
 * - La regla general es de la RAAC 91.128(a)(3): todos los virajes a la izquierda para aterrizar, salvo que se
 *   ordene lo contrario. Vale cuando el aeródromo **no publica nada** sobre el lado.
 * - Si publica algo y acá no se entiende, el lado queda en `null`: la app muestra el texto y no dibuja
 *   (invariante 2). Suponer "izquierda" ahí sería contradecir lo publicado.
 * - Lo publicado viaja siempre entero en `textos`: es lo que vale.
 */

export type Lado = "I" | "D";

export interface Circuito {
  /** Por cabecera ("05": "D"). `null` = publica algo del lado y no se pudo resolver para esa cabecera. */
  lados: Record<string, Lado | null>;
  /** La altura del circuito sobre el terreno, si publica una sola para aviones a pistón. */
  alturaFt: number | null;
  /** El tope, si lo publica ("HGT MAX en el circuito … 1500 FT"). */
  alturaMaxFt: number | null;
  textos: string[];
  fuente: "AIP" | "MADHEL" | "RAAC 91.128";
}

const RUMBOS: Record<string, number> = {
  N: 0, NNE: 22.5, NE: 45, ENE: 67.5, E: 90, ESE: 112.5, SE: 135, SSE: 157.5,
  S: 180, SSW: 202.5, SW: 225, WSW: 247.5, W: 270, WNW: 292.5, NW: 315, NNW: 337.5,
  NORTE: 0, NORESTE: 45, NORDESTE: 45, ESTE: 90, SUDESTE: 135, SURESTE: 135, SUR: 180, SUDOESTE: 225, SUROESTE: 225, OESTE: 270, NOROESTE: 315,
};
const PUNTO = "(?:nor(?:este|deste|oeste)|su[dr](?:este|oeste)|norte|sur|este|oeste|[NS][NS]?[EW]|[EW][NS][EW]|[NSEW])(?![\\p{L}])";
/** El lado tiene que venir después de decir que el circuito se hace ahí, no de una distancia ni de un obstáculo. */
const LADO = new RegExp(
  `(?:exclusivamente|realizar[áa]n?|realizarse|realizarlos|efectuar[áa]n?|efectuarse|ser[áa])[\\s,]*(?:exclusivamente[\\s,]*)?(?:a (?:una )?HGT[^,]{0,30},?\\s*)?(?:hacia\\s+)?(?:al|el|por el)\\s+(${PUNTO})(?:\\s*(?:/|y)\\s*(?:al\\s+)?(${PUNTO}))?`,
  "iu",
);
const PISTA = /\b(\d{1,2}[LRC]?)\s*\/\s*(\d{1,2}[LRC]?)\b/g;

const numero = (c: string) => c.toUpperCase().replace(/^(\d)(?=\D|$)/, "0$1");

export interface CabeceraDePista {
  nombre: string;
  /** Verdadero. */
  rumboT: number;
}

/** De qué lado de la final cae un punto cardinal; `null` si es casi la prolongación de la pista. */
function ladoDe(rumboPista: number, hacia: number): Lado | null {
  const s = Math.sin(((hacia - rumboPista) * Math.PI) / 180);
  // 25°: con una pista 09/27, "al N y NW" sirve por el norte aunque el NW quede a 45°.
  return Math.abs(s) < 0.42 ? null : s > 0 ? "D" : "I";
}

function alturas(textos: string[]): Pick<Circuito, "alturaFt" | "alturaMaxFt"> {
  let max: number | null = null;
  const fijas = new Set<number>();
  for (const t of textos) {
    if (/helic|planeador/i.test(t)) continue;
    for (const m of t.matchAll(/\b(?:HGT\s+)?MAX(?:\s+de)?(?:\s+vuelo)?(?:\s+en el circuito(?: de tr[aá]nsito)?|\s+para volar[^.]{0,80}?AD)?,?\s*(?:ser[áa] |es )?(?:de )?(\d{3,4}) FT/gi)) {
      max = Math.min(max ?? Infinity, Number(m[1]));
    }
    // "2650 FT de altitud" no es altura; y "1500 FT de HGT para turbohélices" no es la de un pistón.
    for (const m of t.matchAll(/\b(?:a|con|tr[aá]nsito|AD) (\d{3,4}) FT(?! de altitud)([^,|]{0,60})/gi)) {
      if (/turboh|reactor/i.test(m[2]) || /por encima de|alcanzar|tope de/i.test(t.slice(Math.max(0, m.index - 30), m.index))) continue;
      if (/ o con una HGT MAX/.test(t) || /permiso de tr[aá]nsito|autorizaci[oó]n/i.test(t)) continue;
      fijas.add(Number(m[1]));
    }
  }
  return { alturaFt: fijas.size === 1 ? [...fijas][0] : null, alturaMaxFt: max };
}

/** Lo que dicen los textos, para las cabeceras de este aeródromo. */
export function leerCircuito(textos: string[], cabeceras: CabeceraDePista[], fuente: Circuito["fuente"]): Circuito {
  const lados: Circuito["lados"] = {};
  const poner = (nombres: string[] | null, lado: (c: CabeceraDePista) => Lado | null) => {
    for (const c of cabeceras) if (!nombres || nombres.includes(c.nombre)) lados[c.nombre] = lado(c);
  };
  for (const t of textos) {
    // "para RWY 10 y 02 … por derecha. Para RWY 20 y 28 circuito normal"
    const porCabecera = [...t.matchAll(/(?:RWY|cabeceras?(?: de pista)?|pistas?)\s+(\d{2}[LRC]?)(?:\s+y\s+(\d{2}[LRC]?))?(?!\s*\/)([^.]*)/gi)]
      .map((m) => ({ cuales: [m[1], m[2]].filter(Boolean).map(numero), resto: m[3] }))
      .filter((x) => /por (?:la )?derecha|por (?:la )?izquierda|circuito normal/i.test(x.resto));
    if (porCabecera.length) {
      for (const x of porCabecera) poner(x.cuales, () => (/derecha/i.test(x.resto) ? "D" : "I"));
      continue;
    }
    if (/virajes (?:por|a) (?:la )?izquierda/i.test(t)) { poner(null, () => "I"); continue; }
    if (/virajes (?:por|a) (?:la )?derecha/i.test(t)) { poner(null, () => "D"); continue; }
    const m = LADO.exec(t);
    if (!m) {
      // Habla de un lado y no se entiende cuál: no se sabe.
      if (/\b(?:al|hacia el|por el) (?:lado )?(?:N|S|E|W|NE|NW|SE|SW)\b[^.]{0,20}(?:del (?:AD|RCL|eje)|de la (?:pista|RWY))/.test(t) && !/distancia MAX/.test(t)) {
        for (const c of cabeceras) if (!(c.nombre in lados)) lados[c.nombre] = null;
      }
      continue;
    }
    const hacia = [m[1], m[2]].filter(Boolean).map((x) => RUMBOS[x.toUpperCase()]);
    // La referencia a una ruta ("al N / NW de la RN N° 33") no es el eje de la pista.
    const ruta = /^\s*(?:de la|del?)\s+(?:RN|RP|Ruta)/i.test(t.slice(m.index + m[0].length));
    const nombradas = [...t.matchAll(PISTA)].flatMap((p) => [numero(p[1]), numero(p[2])]);
    const suyas = nombradas.filter((n) => cabeceras.some((c) => c.nombre === n));
    poner(suyas.length ? suyas : null, (c) => {
      if (ruta) return null;
      const l = [...new Set(hacia.map((h) => ladoDe(c.rumboT, h)).filter((x) => x !== null))];
      return l.length === 1 ? l[0] : null;
    });
  }
  // Donde nadie dice nada del lado, la regla general.
  for (const c of cabeceras) if (!(c.nombre in lados)) lados[c.nombre] = "I";
  return { lados, ...alturas(textos), textos, fuente: textos.length ? fuente : "RAAC 91.128" };
}

/**
 * Lo que el AIP publica (AD 2.20 y 2.22), copiado tal cual: `circuito.test.ts` exige que esté en
 * `src/data/aip/<ICAO>.txt` y que ningún otro AIP hable del lado sin estar acá. El AIP gana sobre MADHEL.
 */
export const CIRCUITOS_AIP: Record<string, string[]> = {
  SATR: ["Circuitos de tránsito para RWY 10 y 02 deberá efectuarse por derecha. Para RWY 20 y 28 circuito normal."],
  SARL: ["Circuito de tránsito de AD se realizará exclusivamente al Oeste del eje de pista 18/36."],
};

let madhel: Map<string, string[]> | null = null;
function publicados(): Map<string, string[]> {
  if (madhel) return madhel;
  madhel = new Map();
  for (const l of fs.readFileSync(path.join(process.cwd(), "src", "data", "madhel-fichas.tsv"), "utf8").split("\n")) {
    if (!l || l.startsWith("#")) continue;
    const c = l.split("\t");
    if (c[5]) madhel.set(c[0], c[5].split(" | "));
  }
  return madhel;
}

/** `pistas` como van en el paquete de la app: ["05/23", rumbo verdadero de la primera, largo]. */
export function circuitoDe(icao: string, local: string, pistas: [string, number, number | null][]): Circuito | null {
  if (!pistas.length) return null;
  const cabeceras = pistas.flatMap(([nombre, rumboT]) => {
    const [a, b] = nombre.split("/");
    return b ? [{ nombre: numero(a), rumboT }, { nombre: numero(b), rumboT: (rumboT + 180) % 360 }] : [];
  });
  const aip = CIRCUITOS_AIP[icao];
  return leerCircuito(aip ?? publicados().get(local) ?? [], cabeceras, aip ? "AIP" : "MADHEL");
}
