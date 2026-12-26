import type { Aircraft } from "@/types";
import type { PuntoResuelto } from "@/lib/resolucion-puntos";
import { aplicarAvion, formularioVacio, sugerirAutonomia, type FormularioPlan, type PilotoParaPlan } from "@/lib/formulario-plan";
import { duracionHhmm, nivelCrucero, rutaItem15, velocidadCrucero, type ElementoRuta } from "@/lib/plan-de-vuelo";

/**
 * De una ruta ya planificada al formulario del plan de vuelo. Lo usan la planilla y el Mapa de la
 * web (`ArmarDesdePlanificador`) y la app de iOS (`/api/app/planes/formulario`). Qué se llena y qué
 * se sugiere está explicado en `ArmarDesdePlanificador`.
 */
export interface RutaPlanificada {
  codigos: string[];
  resueltos: (PuntoResuelto | null)[];
  aeronave: Aircraft | null;
  tasKt: number;
  tasEstimada: boolean;
  altitudFt: number | null;
  minutosTotales: number | null;
  distanciaNm: number;
  litros: number;
  consumoLh: number;
  consumoEstimado: boolean;
  piloto: PilotoParaPlan;
  /** Por qué esa duración. Por defecto, la del planificador con viento; el Mapa la calcula sin viento. */
  motivoEet?: string;
}

/** Los puntos del medio de la ruta, como los necesita la casilla 15. */
function elementosDeRuta(codigos: string[], resueltos: (PuntoResuelto | null)[]): ElementoRuta[] {
  const out: ElementoRuta[] = [];
  for (let i = 1; i < codigos.length - 1; i++) {
    const codigo = codigos[i]?.trim();
    if (!codigo) continue;
    const r = resueltos[i];
    if (r?.clase === "aerovia") out.push({ tipo: "aerovia", designador: codigo });
    else out.push({ tipo: r?.clase ?? "fix", codigo: r?.codigo ?? codigo, lat: r?.lat, lon: r?.lon });
  }
  return out;
}

export function formularioDesdePlanificador(p: RutaPlanificada): FormularioPlan {
  let f = formularioVacio();
  f = p.aeronave ? aplicarAvion(f, p.aeronave, p.piloto) : { ...f, piloto: p.piloto.comandante };
  const ultimo = p.codigos.length - 1;
  const aerodromo = (i: number) =>
    p.codigos[i]?.trim()
      ? { codigo: p.codigos[i].trim().toUpperCase(), nombre: p.resueltos[i]?.label ?? "", lat: p.resueltos[i]?.lat, lon: p.resueltos[i]?.lon }
      : null;
  const ruta = rutaItem15(elementosDeRuta(p.codigos, p.resueltos)) ?? "DCT";
  const origen = { ...f.origen };
  if (!p.tasEstimada) origen.velocidad = "planificador";

  const sugerencias: FormularioPlan["sugerencias"] = {};
  if (p.minutosTotales && p.minutosTotales > 0) {
    sugerencias.eet = {
      valor: duracionHhmm(Math.max(1, Math.round(p.minutosTotales))),
      motivo: p.motivoEet ?? `${Math.round(p.distanciaNm)} NM, con el viento del planificador`,
      ruta,
    };
  }
  if (!p.consumoEstimado) {
    const a = sugerirAutonomia(p.litros, p.consumoLh, "a bordo, del planificador");
    if (a) sugerencias.autonomia = a;
  }

  return {
    ...f,
    salida: aerodromo(0),
    destino: aerodromo(ultimo),
    ruta,
    velocidad: p.tasEstimada ? "" : velocidadCrucero(p.tasKt),
    nivel: p.altitudFt ? nivelCrucero(p.altitudFt) : "",
    origen,
    sugerencias,
  };
}

/* ------------------------------------------------------------ desde la app de iOS */

export interface RutaDeLaApp {
  /** Lo escrito en la ruta, en orden: "SADF", "BENAVIDEZ", "W67", "S34.68/W58.64". */
  tokens: string[];
  /** Lo que el teléfono sabe de cada uno, para lo que el catálogo no conoce (un punto VFR). */
  puntos: ({ nombre: string; lat: number; lon: number } | null)[];
  altitudFt: number | null;
  minutos: number | null;
  distanciaNm: number;
  litros: number | null;
  /** ISO, en UTC. */
  salida: string | null;
  alternativa: string | null;
  conViento: boolean;
}

export function leerRutaParaPlan(x: unknown): RutaDeLaApp | null {
  const o = x && typeof x === "object" ? (x as Record<string, unknown>) : null;
  if (!o || !Array.isArray(o.tokens) || o.tokens.length < 2 || o.tokens.length > 40 || !o.tokens.every((t) => typeof t === "string" && t.trim())) return null;
  const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) && v > 0 ? v : null);
  const lista = Array.isArray(o.puntos) ? o.puntos : [];
  return {
    tokens: o.tokens.map((t: string) => t.trim().toUpperCase().slice(0, 40)),
    puntos: o.tokens.map((_, i) => {
      const p = lista[i] as { nombre?: unknown; lat?: unknown; lon?: unknown } | null | undefined;
      return p && typeof p.lat === "number" && typeof p.lon === "number" ? { nombre: typeof p.nombre === "string" ? p.nombre.slice(0, 80) : "", lat: p.lat, lon: p.lon } : null;
    }),
    altitudFt: num(o.altitudFt),
    minutos: num(o.minutos),
    distanciaNm: num(o.distanciaNm) ?? 0,
    litros: num(o.litros),
    salida: typeof o.salida === "string" && Number.isFinite(Date.parse(o.salida)) ? new Date(o.salida).toISOString() : null,
    alternativa: typeof o.alternativa === "string" && o.alternativa.trim() ? o.alternativa.trim().toUpperCase() : null,
    conViento: o.conViento === true,
  };
}

/** El plan de la app, con el mismo puente que la web. `resolver` es `resolverPunto` con el catálogo. */
export function formularioDesdeLaApp(
  r: RutaDeLaApp,
  aeronave: Aircraft | null,
  piloto: PilotoParaPlan,
  resolver: (codigo: string, antes: string, despues: string) => PuntoResuelto | null,
): FormularioPlan {
  const resueltos = r.tokens.map((t, i): PuntoResuelto | null => {
    const p = resolver(t, r.tokens[i - 1] ?? "", r.tokens[i + 1] ?? "");
    if (p) return p;
    // Lo que el catálogo no conoce (BENAVIDEZ, un punto tocado) va por sus coordenadas: la
    // casilla 15 no admite un nombre.
    const suyo = r.puntos[i];
    return suyo ? { codigo: t, clase: "coordenada", label: suyo.nombre, lat: suyo.lat, lon: suyo.lon } : null;
  });
  const tas = aeronave?.cruise_tas_kt ?? 0, consumo = aeronave?.fuel_burn_lph ?? 0;
  const f = formularioDesdePlanificador({
    codigos: r.tokens, resueltos, aeronave, piloto,
    tasKt: tas, tasEstimada: !(tas > 0), altitudFt: r.altitudFt,
    minutosTotales: r.minutos, distanciaNm: r.distanciaNm,
    litros: r.litros ?? 0, consumoLh: consumo, consumoEstimado: !(consumo > 0) || r.litros === null,
    motivoEet: `${Math.round(r.distanciaNm)} NM${r.conViento ? ", con el viento pronosticado y el ascenso" : ", sin viento"}`,
  });
  return {
    ...f,
    dofUtc: r.salida ? r.salida.slice(0, 10) : f.dofUtc,
    eobtUtc: r.salida ? r.salida.slice(11, 16).replace(":", "") : f.eobtUtc,
    altn1: r.alternativa ? { codigo: r.alternativa, nombre: "" } : f.altn1,
  };
}
