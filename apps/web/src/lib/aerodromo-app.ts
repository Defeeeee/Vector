import type { Airport } from "@/lib/busqueda-aerodromos";
import type { FichaAnac } from "@/lib/ficha-anac";
import type { Clima } from "@/lib/clima-servidor";
import { computeAltitude } from "@/lib/aviation";
import { pistasDesdeMadhel } from "@/lib/briefing";
import {
  SIGNIFICADO,
  cabecerasConViento,
  categoria as categoriaDe,
  franjasDelTaf,
  horaArgentina,
  leerMetar,
  techoFt,
  textoNubes,
  textoViento,
  textoVisibilidad,
  type Categoria,
} from "@/lib/clima-piloto";
import { horaDeObservacion } from "@/lib/frescura";
import { parsearTaf } from "@/lib/meteo-plan";
import { notamSimple, relevantesPrimero, type NotamSimple } from "@/lib/notam-simple";

/**
 * La ficha de un aeródromo **ya leída**, para la app de iOS (0.8): lo mismo que dibuja la ficha de
 * Aeródromos —`ClimaAerodromo`, `NotamEnSimple`, los datos de MADHEL y el AIP— pero como datos,
 * para que la app no repita los lectores del METAR, el TAF y los NOTAM. Puro: lo que viene de
 * afuera (el aeródromo, la ficha compuesta, el clima) entra por parámetro.
 *
 * Las horas van en hora argentina ya escritas (invariante 1); `observadoEn` va en ISO para que la
 * app diga "hace 20 min" con su reloj.
 */
export interface AerodromoApp {
  icao: string;
  local: string | null;
  nombre: string;
  ciudad: string;
  elevacionFt: number | null;
  lat: number | null;
  lon: number | null;
  ficha: {
    uso: string;
    control: string;
    estado: string;
    trafico: string;
    fir: string;
    combustible: string;
    pistas: string[];
    radio: string[];
    telefonos: string[];
    normasParticulares: string;
    aip: { edicion: string; vigenteDesde: string } | null;
    cartas: { letra: string; titulo: string; edicion: string; url: string }[];
  } | null;
  /** `items` null = no se pudieron consultar (invariante 2), no "no hay". */
  notams: {
    fuente: FichaAnac["notamsFuente"];
    capturadoEn: string | null;
    actualizacion: string | null;
    items: { codigo: string; desde: string; hasta: string; original: string; simple: NotamSimple | null }[] | null;
  };
  clima: {
    estacion: { icao: string; nombre: string; distanciaNm: number } | null;
    metar: string;
    observadoEn: string | null;
    categoria: Categoria | null;
    significado: string | null;
    viento: string | null;
    vientoDetalle: string | null;
    visibilidad: string | null;
    nubes: string | null;
    tiempo: string[];
    techoFt: number | null;
    tempC: number | null;
    rocioC: number | null;
    qnhHpa: number | null;
    densidadFt: number | null;
    /** La que conviene primero. Vacío con calma, viento variable o sin pistas conocidas. */
    cabeceras: { nombre: string; frente: number; cruzado: number; lado: string; cruzadoRafaga: number | null }[];
    pistasConocidas: boolean;
    taf: string | null;
    franjas: { como: string; desde: string; hasta: string; categoria: Categoria | null; viento: string | null; visibilidad: string | null; nubes: string | null; tiempo: string[]; texto: string }[];
  } | null;
}

const esCategoria = (c: string | null | undefined): c is Categoria => c === "VFR" || c === "MVFR" || c === "IFR" || c === "LIFR";
const redondo = (n: number) => Math.round(n);

export function armarAerodromoApp(ap: Airport, ficha: FichaAnac | null, clima: Clima | null, ahora: Date): AerodromoApp {
  const m = ficha?.madhel ?? null;
  return {
    icao: ap.icao,
    local: ap.local ?? null,
    nombre: ap.name,
    ciudad: ap.city,
    elevacionFt: ap.elevation ?? null,
    lat: ap.lat ?? null,
    lon: ap.lon ?? null,
    ficha: m
      ? {
          uso: m.condition,
          control: m.control,
          estado: m.status,
          trafico: m.traffic,
          fir: m.fir,
          combustible: m.fuel,
          pistas: m.runways,
          radio: m.radio,
          telefonos: m.telephone,
          normasParticulares: m.particularNorms,
          aip: m.aip ? { edicion: m.aip.edicion, vigenteDesde: m.aip.vigenteDesde } : null,
          cartas: m.cartas.map((c) => ({ letra: c.letra, titulo: c.titulo, edicion: c.edicion, url: c.url })),
        }
      : null,
    notams: {
      fuente: ficha?.notamsFuente ?? null,
      capturadoEn: ficha?.notamsCapturadosEn ?? null,
      actualizacion: ficha?.notamsActualizacion ?? null,
      items: ficha?.notams
        ? relevantesPrimero(ficha.notams, (n) => n.textRaw || n.textEsp || "").map((n) => ({
            codigo: n.code,
            desde: n.from,
            hasta: n.to,
            original: n.textRaw || n.textEsp,
            simple: notamSimple(n.textRaw || n.textEsp || ""),
          }))
        : null,
    },
    clima: leerClima(ap, m?.runways ?? [], clima, ahora),
  };
}

function leerClima(ap: Airport, pistasMadhel: string[], datos: Clima | null, ahora: Date): AerodromoApp["clima"] {
  if (!datos || !datos.metar || datos.metar === "No disponible") return null;
  const c = leerMetar(datos.metar);
  const cat = esCategoria(datos.category) ? datos.category : categoriaDe(c);
  const observado = horaDeObservacion(datos.observadoEn ?? null, datos.metar, ahora);
  const pistas = ap.pistas && ap.pistas.length > 0 ? ap.pistas : pistasDesdeMadhel(pistasMadhel, ap.variacionW);
  const tafCrudo = datos.taf && datos.taf !== "No disponible" ? datos.taf : null;
  const taf = tafCrudo ? parsearTaf(tafCrudo, (observado ?? ahora).toISOString()) : null;
  const v = c.viento;
  return {
    estacion: datos.nearestStation ? { icao: datos.nearestStation.icao, nombre: datos.nearestStation.name, distanciaNm: redondo(datos.nearestStation.distanceNm) } : null,
    metar: datos.metar,
    observadoEn: observado?.toISOString() ?? null,
    categoria: cat,
    significado: cat ? SIGNIFICADO[cat] : null,
    viento: textoViento(v ? { ...v, rafagaKt: null } : null),
    vientoDetalle: v?.rafagaKt ? `Ráfagas de ${v.rafagaKt} kt` : v?.variaEntre ? `Varía de ${v.variaEntre[0]}° a ${v.variaEntre[1]}°` : null,
    visibilidad: c.cavok ? "CAVOK" : textoVisibilidad(c),
    nubes: textoNubes(c),
    tiempo: c.tiempo,
    techoFt: techoFt(c),
    tempC: c.tempC,
    rocioC: c.rocioC,
    qnhHpa: c.qnhHpa,
    densidadFt:
      c.qnhHpa !== null && c.tempC !== null && ap.elevation !== undefined
        ? redondo(computeAltitude({ elevationFt: ap.elevation, qnhHpa: c.qnhHpa, oatC: c.tempC }).densityAltitude)
        : null,
    cabeceras: v
      ? cabecerasConViento(pistas, v).map((x) => ({
          nombre: x.nombre,
          frente: redondo(x.frente),
          cruzado: redondo(x.cruzado),
          lado: x.lado,
          cruzadoRafaga: x.cruzadoRafaga === null ? null : redondo(x.cruzadoRafaga),
        }))
      : [],
    pistasConocidas: pistas.length > 0,
    taf: tafCrudo,
    franjas: taf
      ? franjasDelTaf(taf)
          .filter((f) => f.hasta > ahora.getTime())
          .map((f) => ({
            como: f.como,
            desde: horaArgentina(f.desde),
            hasta: horaArgentina(f.hasta),
            categoria: f.categoria,
            viento: textoViento(f.cond.viento),
            visibilidad: f.cond.cavok ? "CAVOK" : textoVisibilidad(f.cond),
            nubes: textoNubes(f.cond),
            tiempo: f.cond.tiempo,
            texto: f.texto,
          }))
      : [],
  };
}
