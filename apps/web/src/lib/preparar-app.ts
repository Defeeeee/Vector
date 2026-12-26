import { cabecerasConViento, categoria, horaArgentina, leerGrupos, leerMetar, relojArgentina, techoFt, textoNubes, textoViento, textoVisibilidad, type Categoria, type Condiciones } from "./clima-piloto";
import { combustibleVfr } from "./combustible";
import type { NotamItem } from "./ficha-anac";
import { clasificarNotam, parsearTaf, tafALaHora, ventanaDelVuelo, type Ventana } from "./meteo-plan";
import { notamSimple, relevantesPrimero, type NotamSimple } from "./notam-simple";
import { calcularPesoBalanceo, faltaEnPerfil, type PerfilPesoBalanceo } from "./peso-balanceo";
import type { PilotStatus } from "./pilot-status";
import type { Pista } from "./briefing";
import { esDeNoche, solDelDia } from "./sol";
import type { FilaAltitud } from "./vientos-por-altitud";

/**
 * **Planificar, para la app de iOS (0.14)**: todo lo que depende de la ruta, el avión y la hora de
 * salida, ya calculado y ya escrito. Mover la hora cambia el viento, el tiempo, el combustible, el
 * pronóstico, los NOTAM que tocan y la luz que queda, así que sale todo de un solo pedido.
 *
 * Puro: lo de afuera (viento, METAR, TAF, NOTAM, el piloto) entra por parámetro. No inventa cuentas:
 * usa las de la planilla, el plan de vuelo y las calculadoras de la web.
 *
 * "¿Salgo?" **no contesta sí ni no**: dice qué está bien, qué hay que mirar y qué no se sabe
 * (invariante 2). La decisión es del piloto, y así lo escribe la pantalla.
 */

export type Estado = "ok" | "mirar" | "mal" | "nose";

export interface Item {
  clave: "piloto" | "luz" | "combustible" | "peso" | "meteo" | "notam";
  estado: Estado;
  titulo: string;
  detalle: string | null;
  /** El aeródromo del que habla, si es de uno. */
  codigo?: string;
}

/** Los mínimos personales del piloto. `null` = no puso ese. Son suyos, no de la norma. */
export interface Minimos {
  cruzadoKt: number | null;
  techoFt: number | null;
  visibilidadM: number | null;
}

export type Rol = "salida" | "destino" | "alternativa" | "paso";

export interface AerodromoEntrada {
  rol: Rol;
  codigo: string;
  nombre: string;
  lat: number;
  lon: number;
  /** Qué parte de la ruta va recorrida al pasar por ahí, de 0 a 1. */
  avance: number;
  pistas: Pista[];
  metar: { estacion: string; distanciaNm: number; crudo: string; observado: Date | null } | null;
  taf: { estacion: string; distanciaNm: number; crudo: string } | null;
  metarLeido: boolean;
  tafLeido: boolean;
  /** `null` = no se pudieron consultar. */
  notams: NotamItem[] | null;
}

export interface EntradaPreparar {
  ahora: Date;
  salida: Date;
  altitudFt: number;
  distanciaNm: number;
  /** Las puntas de la ruta, sean o no aeródromos. */
  origen: { codigo: string; lat: number; lon: number };
  destino: { codigo: string; lat: number; lon: number };
  /** Eligió un avión, aunque no se haya podido leer: `avion` es `null` en los dos casos. */
  hayAvionElegido: boolean;
  avion: { tasKt: number | null; consumoLh: number | null; tanqueL: number | null; perfil: PerfilPesoBalanceo | null } | null;
  /** La tabla de altitudes; `null` si no hay viento (o no hay TAS). */
  filas: FilaAltitud[] | null;
  /** Lo más alto del terreno en la ruta, medido por el teléfono; `null` si no se sabe. */
  terrenoFt: number | null;
  /** De destino a alternativa. */
  alternativaNm: number | null;
  /** GS estimada hacia la alternativa; `null` = la TAS. */
  alternativaGsKt: number | null;
  litros: number | null;
  /** Lo cargado por estación; `null` = no cargó nada, y el peso no se sabe. */
  cargas: Record<string, number> | null;
  minimos: Minimos;
  aerodromos: AerodromoEntrada[];
  /** `null` = no se pudo leer. */
  piloto: PilotStatus | null;
}

/** Margen sobre lo más alto de la ruta para recomendar una altitud. Es prudencia nuestra, no una norma. */
export const MARGEN_TERRENO_FT = 1000;
/** Hasta cuándo un METAR dice algo de la hora del vuelo. */
const METAR_SIRVE_MS = 90 * 60_000;
/** Luz que queda al llegar con la que ya conviene mirar el reloj. */
const LUZ_JUSTA_MIN = 45;

const miles = (n: number) => String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ".");
const entero = (n: number) => String(Math.round(n));
export const duracion = (min: number) => {
  const m = Math.max(0, Math.round(min));
  return m < 60 ? `${m} min` : `${Math.floor(m / 60)} h${m % 60 ? ` ${m % 60} min` : ""}`;
};
const km = (m: number) => (m >= 5000 ? `${String(Math.round(m / 100) / 10).replace(".", ",")} km` : `${miles(m)} m`);

/* ------------------------------------------------------------------ altitud */

export interface AltitudApp {
  altitudFt: number;
  minutos: number | null;
  litros: number | null;
  gsKt: number | null;
  /** Positivo empuja, negativo frena. */
  colaKt: number | null;
  cruzadaKt: number | null;
  viento: string | null;
  mejor: boolean;
  /** Queda a menos de `MARGEN_TERRENO_FT` de lo más alto de la ruta. */
  baja: boolean;
  /** Nivel de crucero VFR para todas las derrotas de la ruta (RAAC 91.159); `null` si no se sabe. */
  vfr: boolean | null;
  motivo: string | null;
}

const MOTIVOS = { viento: "Sin pronóstico de viento", imposible: "El viento no deja avanzar", "no-nivela": "La ruta se termina antes de nivelar" } as const;

/** La tabla para la pantalla. La mejor es la de menos tiempo **entre las que pasan el terreno**. */
export function altitudesParaLaApp(filas: FilaAltitud[], terrenoFt: number | null): AltitudApp[] {
  const baja = (f: FilaAltitud) => terrenoFt !== null && f.altitudFt < terrenoFt + MARGEN_TERRENO_FT;
  let mejor: FilaAltitud | null = null;
  for (const f of filas) {
    if (!f.datos || baja(f)) continue;
    if (!mejor || Math.round(f.datos.minutos) < Math.round(mejor.datos!.minutos)) mejor = f;
  }
  return filas.map((f) => ({
    altitudFt: f.altitudFt,
    minutos: f.datos?.minutos ?? null,
    litros: f.datos?.litros ?? null,
    gsKt: f.datos?.gsKt ?? null,
    colaKt: f.datos?.colaKt ?? null,
    cruzadaKt: f.datos?.cruzadaKt ?? null,
    viento: f.datos ? textoViento({ dirT: Math.round(f.datos.viento.direccion) || 360, kt: Math.round(f.datos.viento.velocidad), rafagaKt: null, variaEntre: null }) : null,
    mejor: f === mejor,
    baja: baja(f),
    vfr: f.vfr && f.vfr.coinciden !== null ? f.vfr.coinciden === f.vfr.tramos : null,
    motivo: f.motivo ? MOTIVOS[f.motivo] : null,
  }));
}

/* -------------------------------------------------------------- meteorología */

interface Momento {
  cond: Condiciones;
  /** "METAR de las 12:00" o "Pronóstico". */
  de: string;
  /** TEMPO y PROB: puede pasar, no es lo que se espera todo el rato. */
  aRatos: boolean;
}

const cuerpoDelGrupo = (texto: string) =>
  texto.split(/\s+/).filter((x) => !/^(FM\d{6}|BECMG|TEMPO|PROB\d{2}|\d{4}\/\d{4}|T[XN]M?\d{2}\/\d{4}Z)$/.test(x));

/** Un BECMG cambia sólo lo que nombra: lo demás sigue como estaba. */
function encima(base: Condiciones, cambio: Condiciones): Condiciones {
  const nubes = cambio.nubes.length > 0 || cambio.sinNubes;
  return {
    ...base,
    viento: cambio.viento ?? base.viento,
    visibilidadM: cambio.visibilidadM ?? base.visibilidadM,
    cavok: cambio.cavok || (base.cavok && !nubes && cambio.visibilidadM === null),
    tiempo: cambio.tiempo.length ? cambio.tiempo : cambio.sinTiempo || cambio.cavok ? [] : base.tiempo,
    nubes: nubes ? cambio.nubes : base.nubes,
    sinNubes: nubes ? cambio.sinNubes : base.sinNubes,
  };
}

function momentos(a: AerodromoEntrada, hora: Date, ahora: Date): { lista: Momento[]; falta: string | null } {
  const lista: Momento[] = [];
  if (a.metar?.observado && Math.abs(hora.getTime() - a.metar.observado.getTime()) <= METAR_SIRVE_MS) {
    lista.push({ cond: leerMetar(a.metar.crudo), de: `METAR de las ${relojArgentina(a.metar.observado.getTime())}`, aRatos: false });
  }
  let falta: string | null = null;
  const taf = a.taf ? parsearTaf(a.taf.crudo, ahora.toISOString()) : null;
  const lineas = taf ? tafALaHora(taf, hora.getTime()) : null;
  if (lineas) {
    let base = leerGrupos(cuerpoDelGrupo(lineas[0]));
    for (const l of lineas.slice(1).filter((x) => x.startsWith("BECMG"))) base = encima(base, leerGrupos(cuerpoDelGrupo(l)));
    lista.push({ cond: base, de: "Pronóstico", aRatos: false });
    for (const l of lineas.slice(1).filter((x) => !x.startsWith("BECMG"))) lista.push({ cond: leerGrupos(cuerpoDelGrupo(l)), de: "Pronóstico, a ratos", aRatos: true });
  } else if (taf) {
    falta = hora.getTime() >= taf.hasta ? `El TAF llega hasta ${horaArgentina(taf.hasta)}: todavía no cubre esa hora.` : `El TAF empieza ${horaArgentina(taf.desde)}.`;
  } else if (a.taf) falta = "El TAF no se pudo interpretar: leelo entero.";
  else falta = a.tafLeido ? "No hay TAF de este aeródromo ni de uno a menos de 60 NM." : "No se pudo leer el TAF.";
  return { lista, falta };
}

const DIGNO: Record<Categoria, number> = { VFR: 0, MVFR: 1, IFR: 2, LIFR: 3 };
const PELIGROSO = /tormenta|granizo|engelante|embudo|ceniza|turbon/i;

/** Lo que no da contra los mínimos del piloto o, sin mínimos, lo que ya es justo para un VFR. */
function peros(m: Momento, pistas: Pista[], min: Minimos): { texto: string; grave: boolean }[] {
  const out: { texto: string; grave: boolean }[] = [];
  const c = m.cond;
  const techo = techoFt(c);
  const v = c.viento;
  if (v && min.cruzadoKt !== null) {
    const cruzado = (kt: number): number | null => {
      if (v.dirT === null) return kt; // variable: puede venir todo de costado
      const cab = cabecerasConViento(pistas, { ...v, kt, rafagaKt: null });
      return cab.length ? Math.min(...cab.filter((x) => x.frente >= -0.5).map((x) => x.cruzado)) : null;
    };
    const kt = Math.max(v.kt, v.rafagaKt ?? 0);
    const x = kt > 0 ? cruzado(kt) : 0;
    if (x !== null && Math.round(x) > min.cruzadoKt) out.push({ texto: `Cruzado de ${entero(x)} kt${v.rafagaKt ? " con la ráfaga" : ""}${v.dirT === null ? " (viento variable)" : ""}, tu mínimo es ${entero(min.cruzadoKt)}`, grave: true });
  }
  if (min.techoFt !== null && techo !== null && techo < min.techoFt) out.push({ texto: `Techo a ${miles(techo)} ft, tu mínimo es ${miles(min.techoFt)}`, grave: true });
  if (min.visibilidadM !== null && c.visibilidadM !== null && c.visibilidadM < min.visibilidadM) out.push({ texto: `Visibilidad ${km(c.visibilidadM)}, tu mínimo es ${km(min.visibilidadM)}`, grave: true });
  const cat = categoria(c);
  if (cat && cat !== "VFR" && !out.some((o) => /Techo|Visibilidad/.test(o.texto))) {
    const que = [techo !== null && techo <= 3000 ? `techo a ${miles(techo)} ft` : null, c.visibilidadM !== null && c.visibilidadM <= 8047 ? `visibilidad ${km(c.visibilidadM)}` : null].filter(Boolean).join(" y ");
    out.push({ texto: que ? que[0].toUpperCase() + que.slice(1) : "Techo o visibilidad justos", grave: DIGNO[cat] >= 2 });
  }
  const malo = c.tiempo.filter((t) => PELIGROSO.test(t));
  if (malo.length || c.nubes.some((n) => n.tipo === "CB")) out.push({ texto: malo.length ? malo.join(", ").replace(/^./, (x) => x.toUpperCase()) : "Nubes de tormenta (CB)", grave: true });
  return out;
}

export interface AerodromoPreparado {
  rol: Rol;
  codigo: string;
  nombre: string;
  /** La hora de paso, en hora argentina; null si no se sabe el tiempo de vuelo (el clima es el de la salida). */
  hora: string | null;
  estado: Estado;
  resumen: string;
  /** Todo lo que no da, con de dónde salió. */
  peros: string[];
  /** Cada fuente leída: "METAR de las 12:00", el viento, la visibilidad y las nubes. */
  condiciones: { de: string; viento: string | null; visibilidad: string | null; nubes: string | null; tiempo: string[] }[];
  /** "Morón, a 12 NM", si los informes no son del aeródromo. */
  estacion: string | null;
  metar: string | null;
  taf: string | null;
  /** La pista más conveniente con el viento de esa hora. */
  pista: { cabecera: string; frenteKt: number; cruzadoKt: number } | null;
  notams: { afectan: NotamApp[]; revisar: NotamApp[]; permanentes: number; enOtroHorario: number } | null;
}
export interface NotamApp {
  codigo: string;
  simple: NotamSimple | null;
  original: string;
}

function leerAerodromo(a: AerodromoEntrada, hora: Date, e: EntradaPreparar, ventana: Ventana, seSabe: boolean): AerodromoPreparado {
  const { lista, falta } = momentos(a, hora, e.ahora);
  const encontrados = lista.flatMap((m) => peros(m, a.pistas, e.minimos).map((p) => ({ ...p, m })));
  const firmes = encontrados.filter((p) => !p.m.aRatos);
  const estado: Estado = firmes.some((p) => p.grave) ? "mal" : encontrados.length ? "mirar" : !lista.length || falta ? "nose" : "ok";
  const principal = lista.find((m) => m.de === "Pronóstico") ?? lista[0];
  const c = principal?.cond;
  // Sin pronóstico para esa hora, lo de ahora vale como dato, no como respuesta.
  const enEsteMomento = !c && a.metar ? leerMetar(a.metar.crudo) : null;
  const resumir = (x: Condiciones) => [textoViento(x.viento), x.cavok ? "CAVOK" : textoVisibilidad(x), x.cavok ? null : textoNubes(x)].filter(Boolean).join(" · ");
  const cab = c?.viento ? cabecerasConViento(a.pistas, c.viento)[0] : undefined;
  const deOtra = [a.metar, a.taf].find((x) => x && x.distanciaNm > 0);
  const vistos = new Set<string>();
  const textos = encontrados.map((p) => `${p.texto} (${p.m.de.replace(/^P/, "p")})`).filter((t) => !vistos.has(t) && vistos.add(t));
  const deNotam = (n: NotamItem): NotamApp => ({ codigo: n.code, simple: notamSimple(n.textRaw || n.textEsp || ""), original: n.textRaw || n.textEsp });
  const clases = (a.notams ?? []).map((n) => ({
    n,
    clase: clasificarNotam({ codigo: n.code, desde: n.from, hasta: /^\d/.test(n.to) ? n.to : null, texto: n.textRaw || n.textEsp }, ventana),
  }));
  const de = (k: string) => relevantesPrimero(clases.filter((x) => x.clase === k).map((x) => x.n), (n) => n.textRaw || n.textEsp || "").map(deNotam);
  return {
    rol: a.rol,
    codigo: a.codigo,
    nombre: a.nombre,
    hora: seSabe ? relojArgentina(hora.getTime()) : null,
    estado,
    resumen: textos[0] ?? (c && resumir(c)) ?? [falta ?? "Sin informes.", enEsteMomento && `Ahora: ${resumir(enEsteMomento)}.`].filter(Boolean).join(" "),
    peros: [...textos, ...(falta ? [falta] : [])],
    condiciones: lista.map((m) => ({ de: m.de, viento: textoViento(m.cond.viento), visibilidad: m.cond.cavok ? "CAVOK" : textoVisibilidad(m.cond), nubes: m.cond.cavok ? null : textoNubes(m.cond), tiempo: m.cond.tiempo })),
    estacion: deOtra ? `${deOtra.estacion}, a ${deOtra.distanciaNm} NM` : null,
    metar: a.metar?.crudo ?? null,
    taf: a.taf?.crudo ?? null,
    pista: cab ? { cabecera: cab.nombre, frenteKt: Math.round(cab.frente), cruzadoKt: Math.round(cab.cruzado) } : null,
    notams: a.notams ? { afectan: de("afecta"), revisar: de("revisar"), permanentes: clases.filter((x) => x.clase === "permanente").length, enOtroHorario: clases.filter((x) => x.clase === "noEnTuHorario").length } : null,
  };
}

/* ------------------------------------------------------------------- todo junto */

export interface Preparado {
  calculado: string;
  salida: string;
  /** ISO; `null` sin el tiempo de vuelo. */
  llegada: string | null;
  minutos: number | null;
  /** `false`: el tiempo es distancia sobre TAS, sin viento ni ascenso. */
  conViento: boolean;
  altitudes: AltitudApp[] | null;
  /** Por qué no hay tabla. */
  sinAltitudes: string | null;
  sol: { puesta: string | null; noche: string | null; margenMin: number | null; deNoche: boolean } | null;
  combustible: {
    vueloL: number;
    alternativaL: number | null;
    reservaL: number;
    reservaMin: number;
    minimoL: number;
    tanqueL: number | null;
    /** Lo que sobra sobre el mínimo, en minutos de vuelo; negativo si falta. */
    sobraMin: number | null;
  } | null;
  peso: { falta: string[]; unidad: string | null; despegue: number | null; maximo: number | null; avisos: string[] } | null;
  aerodromos: AerodromoPreparado[];
  items: Item[];
}

const ESTADO_PILOTO: Record<string, Estado> = { vigente: "ok", sin_recencia: "mirar", documento_faltante: "nose", datos_no_disponibles: "nose" };

export function preparar(e: EntradaPreparar): Preparado {
  const tas = e.avion?.tasKt ?? null;
  const consumo = e.avion?.consumoLh ?? null;
  const altitudes = e.filas ? altitudesParaLaApp(e.filas, e.terrenoFt) : null;
  const fila = altitudes?.find((f) => f.altitudFt === e.altitudFt);
  const conViento = fila?.minutos != null;
  const minutos = fila?.minutos ?? (tas && tas > 0 ? (e.distanciaNm / tas) * 60 : null);
  const llegada = minutos !== null ? new Date(e.salida.getTime() + minutos * 60_000) : null;

  const { origen, destino } = e;
  const alternativa = e.aerodromos.find((a) => a.rol === "alternativa");
  const gsAlt = e.alternativaGsKt ?? tas;
  const minAlt = e.alternativaNm !== null && gsAlt && gsAlt > 0 ? (e.alternativaNm / gsAlt) * 60 : null;
  const enAlternativa = llegada && minAlt !== null ? new Date(llegada.getTime() + minAlt * 60_000) : null;

  const ventana = ventanaDelVuelo(e.salida.getTime(), (enAlternativa ?? llegada ?? e.salida).getTime());
  const horaDe = (a: AerodromoEntrada) => (a.rol === "alternativa" ? (enAlternativa ?? llegada ?? e.salida) : new Date(e.salida.getTime() + (minutos ?? 0) * a.avance * 60_000));
  const aerodromos = e.aerodromos.map((a) => leerAerodromo(a, horaDe(a), e, ventana, a.rol === "salida" || minutos !== null));
  const items: Item[] = [];
  const sinAvion = e.hayAvionElegido ? "No pude leer el avión de tu Hangar." : "Elegí el avión.";

  // El piloto, a la fecha del vuelo.
  items.push(
    e.piloto
      ? { clave: "piloto", estado: ESTADO_PILOTO[e.piloto.estado] ?? "mal", titulo: e.piloto.puede, detalle: [e.piloto.paraVolver ?? null, /^\d/.test(e.piloto.seccion) ? `RAAC ${e.piloto.seccion}` : null].filter(Boolean).join(" ") || null }
      : { clave: "piloto", estado: "nose", titulo: "No pude leer si podés volar", detalle: "Mirá el inicio de Vector cuando tengas señal." },
  );

  // La luz: la noche es la de la RAAC 61.001, desde el fin del crepúsculo civil.
  const deNoche =
    esDeNoche(e.salida, origen.lat, origen.lon) || (llegada ? esDeNoche(llegada, destino.lat, destino.lon) : false);
  let sol: Preparado["sol"] = null;
  if (llegada) {
    const s = solDelDia(llegada, destino.lat, destino.lon);
    const margen = s.puesta !== null ? Math.round((s.puesta - llegada.getTime()) / 60_000) : null;
    sol = { puesta: s.puesta !== null ? relojArgentina(s.puesta) : null, noche: s.finCrepusculo !== null ? relojArgentina(s.finCrepusculo) : null, margenMin: margen, deNoche };
    const antes = solDelDia(e.salida, origen.lat, origen.lon).salida;
    const oscuro = antes !== null && e.salida.getTime() < antes;
    if (margen === null) items.push({ clave: "luz", estado: "nose", titulo: "No sé a qué hora se pone el sol ahí", detalle: null });
    else if (deNoche) items.push({ clave: "luz", estado: "mirar", titulo: "Parte del vuelo es de noche", detalle: `En ${destino.codigo} el sol se pone a las ${sol.puesta} y es noche desde las ${sol.noche ?? "—"}. La reserva pasa a 45 minutos.` });
    else if (oscuro) items.push({ clave: "luz", estado: "mirar", titulo: "Salís antes de que salga el sol", detalle: `En ${origen.codigo} sale a las ${relojArgentina(antes!)}.` });
    else if (margen < LUZ_JUSTA_MIN) items.push({ clave: "luz", estado: "mirar", titulo: margen >= 0 ? `Llegás con ${duracion(margen)} de luz` : "Llegás con el sol ya puesto", detalle: `En ${destino.codigo} el sol se pone a las ${sol.puesta}; la noche empieza a las ${sol.noche ?? "—"}.` });
    else items.push({ clave: "luz", estado: "ok", titulo: `Llegás con ${duracion(margen)} de luz`, detalle: `En ${destino.codigo} el sol se pone a las ${sol.puesta}.` });
  }

  // Combustible: RAAC 91.151 (vuelo más reserva) y, si hay alternativa, llegar a ella.
  const base = minutos !== null && consumo && consumo > 0 ? combustibleVfr({ minutosVuelo: minutos, consumoLh: consumo, noche: deNoche || (enAlternativa && alternativa ? esDeNoche(enAlternativa, alternativa.lat, alternativa.lon) : false) }) : null;
  let combustible: Preparado["combustible"] = null;
  if (base) {
    const altL = minAlt !== null ? (minAlt / 60) * consumo! : null;
    const minimoL = Math.ceil(base.vueloL + base.reservaL + (altL ?? 0) - 1e-9);
    const sobraMin = e.litros !== null ? ((e.litros - (base.vueloL + base.reservaL + (altL ?? 0))) / consumo!) * 60 : null;
    combustible = { vueloL: base.vueloL, alternativaL: altL, reservaL: base.reservaL, reservaMin: base.reservaMin, minimoL, tanqueL: e.avion?.tanqueL ?? null, sobraMin };
    const cuenta = `Mínimo ${minimoL} L: vuelo ${Math.ceil(base.vueloL)}${altL !== null ? `, alternativa ${Math.ceil(altL)}` : ""} y ${base.reservaMin} min de reserva (RAAC 91.151). Sin rodaje ni demoras.`;
    if (combustible.tanqueL !== null && minimoL > combustible.tanqueL) items.push({ clave: "combustible", estado: "mal", titulo: `No entra: hacen falta ${minimoL} L y el tanque lleva ${entero(combustible.tanqueL)}`, detalle: cuenta });
    else if (e.litros === null) items.push({ clave: "combustible", estado: "nose", titulo: `Necesitás ${minimoL} L o más`, detalle: `${cuenta} Poné cuánto cargás.` });
    else if (sobraMin! < -0.5) items.push({ clave: "combustible", estado: "mal", titulo: `Faltan ${Math.ceil(minimoL - e.litros)} L`, detalle: cuenta });
    else items.push({ clave: "combustible", estado: sobraMin! < 15 ? "mirar" : "ok", titulo: `Te sobran ${duracion(Math.max(0, sobraMin!))} sobre el mínimo`, detalle: cuenta });
  } else items.push({ clave: "combustible", estado: "nose", titulo: "No puedo calcular el combustible", detalle: e.avion ? "Falta la TAS o el consumo del avión: se cargan en el Hangar." : sinAvion });

  // Peso y balanceo, con el combustible que cargás.
  let peso: Preparado["peso"] = null;
  if (e.avion) {
    const p = e.avion.perfil;
    const falta = p ? faltaEnPerfil(p) : ["los datos del manual"];
    if (!p || falta.length) {
      peso = { falta, unidad: null, despegue: null, maximo: null, avisos: [] };
      items.push({ clave: "peso", estado: "nose", titulo: "Sin peso y balanceo", detalle: `Falta ${falta.join(", ")} de este avión.` });
    } else if (!e.cargas || e.litros === null) {
      peso = { falta: [], unidad: p.unidadPeso, despegue: null, maximo: p.maxDespegue, avisos: [] };
      items.push({ clave: "peso", estado: "nose", titulo: "Falta la carga", detalle: e.litros === null ? "Poné quién va, el equipaje y el combustible." : "Poné quién va y el equipaje." });
    } else {
      const deposito = p.estaciones.filter((x) => x.combustible);
      // Con más de un tanque no se sabe cómo se reparte: vale lo que cargó en cada uno.
      const cargas = deposito.length === 1 ? { ...e.cargas, [deposito[0].id]: e.litros } : e.cargas;
      const r = calcularPesoBalanceo(p, cargas, base?.vueloL ?? 0);
      peso = { falta: [], unidad: p.unidadPeso, despegue: r.despegue.peso, maximo: p.maxDespegue, avisos: r.avisos };
      const libre = p.maxDespegue - r.despegue.peso;
      items.push(
        r.avisos.length
          ? { clave: "peso", estado: "mal", titulo: "El peso y balanceo no da", detalle: r.avisos.join(" ") }
          : { clave: "peso", estado: "ok", titulo: `${miles(r.despegue.peso)} ${p.unidadPeso} al despegue, ${miles(libre)} libres`, detalle: "Centro de gravedad adentro al despegar y al aterrizar. Manda el manual." },
      );
    }
  }

  for (const a of aerodromos) {
    items.push({ clave: "meteo", codigo: a.codigo, estado: a.estado, titulo: `${a.codigo}${a.hora ? ` a las ${a.hora}` : ""}: ${a.resumen}`, detalle: a.peros.slice(a.peros[0] === a.resumen ? 1 : 0).join(" ") || (a.estacion ? `Informes de ${a.estacion}.` : null) });
  }
  for (const a of aerodromos) {
    const n = a.notams;
    if (!n) {
      items.push({ clave: "notam", codigo: a.codigo, estado: "nose", titulo: `${a.codigo}: no pude leer los NOTAM`, detalle: null });
      continue;
    }
    // Los que no se reconocen también cuentan: no se sabe si importan.
    const importan = n.afectan.filter((x) => !x.simple || x.simple.relevante);
    const cierre = n.afectan.find((x) => x.simple?.tipo === "cierre");
    const dudosos = n.revisar.filter((x) => !x.simple || x.simple.relevante);
    if (importan.length || dudosos.length) {
      const x = cierre ?? importan[0] ?? dudosos[0];
      const mas = importan.length + dudosos.length - 1;
      items.push({ clave: "notam", codigo: a.codigo, estado: cierre ? "mal" : "mirar", titulo: `${a.codigo}: ${x.simple?.titulo ?? "un NOTAM para leer"}${mas ? ` y ${mas} más` : ""}`, detalle: !importan.length ? "Revisá el horario: no lo pude cruzar con el tuyo." : null });
    } else items.push({ clave: "notam", codigo: a.codigo, estado: "ok", titulo: `${a.codigo}: ningún NOTAM que te toque a esa hora`, detalle: n.permanentes ? `Hay ${n.permanentes} permanentes.` : null });
  }

  return {
    calculado: e.ahora.toISOString(),
    salida: e.salida.toISOString(),
    llegada: llegada?.toISOString() ?? null,
    minutos,
    conViento,
    altitudes,
    sinAltitudes: altitudes ? null : !e.avion ? sinAvion : !tas ? "Al avión le falta la TAS: se carga en el Hangar." : "No hay pronóstico de viento para esa hora.",
    sol,
    combustible,
    peso,
    aerodromos,
    items,
  };
}

/* ------------------------------------------------------------------- el pedido */

export interface PedidoPreparar {
  puntos: { codigo: string; nombre: string; lat: number; lon: number }[];
  altitudFt: number;
  salida: Date;
  avionId: string | null;
  litros: number | null;
  cargas: Record<string, number> | null;
  alternativa: string | null;
  terrenoFt: number | null;
  minimos: Minimos;
  /** Lo que el teléfono le preguntó a ANAC, por aeródromo, tal cual contestó. */
  notams: Record<string, unknown>;
}

const MAX_PUNTOS = 60;

/** Lee el pedido de la app sin creerle nada: lo que no es un número razonable queda en `null`. */
export function leerPedidoPreparar(x: unknown): PedidoPreparar | { error: string } {
  const c = (x && typeof x === "object" ? x : {}) as Record<string, unknown>;
  const num = (v: unknown, min: number, max: number): number | null => (typeof v === "number" && Number.isFinite(v) && v >= min && v <= max ? v : null);
  const obj = (v: unknown) => (v && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : null);
  if (!Array.isArray(c.puntos) || c.puntos.length < 2) return { error: "La ruta necesita dos puntos" };
  if (c.puntos.length > MAX_PUNTOS) return { error: `Hasta ${MAX_PUNTOS} puntos` };
  const puntos: PedidoPreparar["puntos"] = [];
  for (const p of c.puntos) {
    const o = obj(p);
    const lat = num(o?.lat, -90, 90), lon = num(o?.lon, -180, 180);
    if (!o || lat === null || lon === null) return { error: "Un punto no tiene coordenadas" };
    puntos.push({ codigo: String(o.codigo ?? "").toUpperCase().slice(0, 40), nombre: String(o.nombre ?? "").slice(0, 80), lat, lon });
  }
  const altitudFt = num(c.altitudFt, 0, 20000);
  if (altitudFt === null) return { error: "Altitud fuera de rango" };
  const salida = typeof c.salida === "string" ? Date.parse(c.salida) : NaN;
  if (!Number.isFinite(salida)) return { error: "Falta la hora de salida" };
  const cargas = obj(c.cargas);
  const m = obj(c.minimos) ?? {};
  return {
    puntos,
    altitudFt,
    salida: new Date(salida),
    avionId: typeof c.avionId === "string" && c.avionId ? c.avionId : null,
    litros: num(c.litros, 0, 5000),
    cargas: cargas ? Object.fromEntries(Object.entries(cargas).filter((e): e is [string, number] => num(e[1], 0, 5000) !== null)) : null,
    alternativa: typeof c.alternativa === "string" && c.alternativa.trim() ? c.alternativa.trim().toUpperCase() : null,
    terrenoFt: num(c.terrenoFt, -200, 30000),
    minimos: { cruzadoKt: num(m.cruzadoKt, 1, 99), techoFt: num(m.techoFt, 100, 20000), visibilidadM: num(m.visibilidadM, 100, 20000) },
    notams: obj(c.notams) ?? {},
  };
}
