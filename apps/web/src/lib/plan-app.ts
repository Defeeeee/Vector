import { leerFormulario, localDesdeUtc, revisar } from "@/lib/formulario-plan";
import { eobtVigente, MAXIMO_DEMORAS, planVigente as planConDemoras, type Demora } from "@/lib/demora-plan";
import { mensajeFpl } from "@/lib/plan-de-vuelo";
import { planAlMapa } from "@/lib/plan-al-mapa";
import { horariosDelPlan, preguntarSiVolo, prefillDesdePlan } from "@/lib/plan-cierre";
import type { PlanGuardado, PlanResumen, RespuestaOficina } from "@/lib/plan-de-vuelo-servidor";

/**
 * Un plan de vuelo **ya leído**, para la app de iOS (0.10): lo que la lista y el editor de la web
 * calculan con `revisar`, `eobtVigente` y `plan-cierre`, como datos. La app no repite la revisión
 * casilla por casilla: es la regla de la ENR 1.10 y vive acá, con sus tests.
 *
 * Las horas en hora argentina van escritas (invariante 1) y también en UTC, como el formulario.
 */
export type EstadoPlan = "borrador" | "listo" | "presentado" | "volado" | "cancelado" | "descartado";

export interface PlanAppResumen {
  id: string;
  salida: string | null;
  destino: string | null;
  matricula: string | null;
  estado: EstadoPlan;
  /** "dom 6 dic 15:30" en hora argentina, o null sin fecha y hora. */
  salidaArgentina: string | null;
  /** "06/12 1830Z". */
  salidaUtc: string | null;
  respuesta: PlanResumen["respuesta_estado"];
  actualizado: string;
}

export interface PlanApp extends PlanAppResumen {
  completo: boolean;
  porcentaje: number;
  errores: { campo: string; mensaje: string }[];
  avisos: { campo: string; mensaje: string }[];
  /** El mensaje FPL en una línea; null mientras le falte algo. */
  fpl: string | null;
  ruta: string;
  nivel: string;
  velocidad: string;
  eet: string;
  autonomia: string;
  personas: string;
  demoras: number;
  /** Se puede mandar una demora: presentado, vigente y con menos de 3. */
  puedeDemorar: boolean;
  puedeCancelar: boolean;
  puedeMandar: boolean;
  /** Ya pasó la llegada estimada y no se registró: "¿Ya volaste?". */
  preguntarSiVolo: boolean;
  /** La ruta como se escribe en el Mapa ("SADM VM SRDL") y lo que no se puede dibujar. */
  mapa: { ruta: string; salteados: string[]; aircraftId: string | null };
  /** Para "Registrar el vuelo": avión, ruta y fecha argentina, **nunca horarios** (Federico). */
  registrar: { aircraftId: string | null; ruta: string | null; fecha: string | null } | null;
  envios: { tipo: string; a: string; hora: string }[];
  respuestas: { de: string; asunto: string; texto: string; clasificacion: string; hora: string }[];
}

const DIAS = ["dom", "lun", "mar", "mié", "jue", "vie", "sáb"];
const MESES = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];

/** "dom 6 dic 15:30" a partir de la fecha y hora argentinas ya convertidas. */
function textoArgentina(dof: string | null, eobt: string | null): string | null {
  if (!dof || !eobt) return null;
  const l = localDesdeUtc(dof, eobt);
  if (!l) return null;
  const [a, m, d] = l.fecha.split("-").map(Number);
  const dia = new Date(Date.UTC(a, m - 1, d)).getUTCDay();
  return `${DIAS[dia]} ${d} ${MESES[m - 1]} ${l.hora}`;
}

function textoUtc(dof: string | null, eobt: string | null): string | null {
  if (!dof || !eobt || !/^\d{4}-\d{2}-\d{2}$/.test(dof) || !/^\d{4}$/.test(eobt)) return null;
  return `${dof.slice(8, 10)}/${dof.slice(5, 7)} ${eobt}Z`;
}

/** Una hora ISO como "6/12 15:30" en hora argentina (UTC−3, sin horario de verano). */
function isoArgentina(iso: string | null | undefined): string {
  const t = iso ? Date.parse(iso) : NaN;
  if (!Number.isFinite(t)) return "";
  const d = new Date(t - 3 * 3_600_000);
  const dd = (n: number) => String(n).padStart(2, "0");
  return `${d.getUTCDate()}/${d.getUTCMonth() + 1} ${dd(d.getUTCHours())}:${dd(d.getUTCMinutes())}`;
}

function estadoDe(p: PlanResumen): EstadoPlan {
  if (p.vuelo_id) return "volado";
  if (p.cancelado_at) return "cancelado";
  if (p.descartado_at) return "descartado";
  if (p.enviado_at) return "presentado";
  return p.completo ? "listo" : "borrador";
}

export function resumenPlanApp(p: PlanResumen): PlanAppResumen {
  return {
    id: p.id,
    salida: p.salida,
    destino: p.destino,
    matricula: p.matricula,
    estado: estadoDe(p),
    salidaArgentina: textoArgentina(p.dof, p.eobt),
    salidaUtc: textoUtc(p.dof, p.eobt),
    respuesta: p.respuesta_estado ?? null,
    actualizado: p.updated_at,
  };
}

export function armarPlanApp(g: PlanGuardado, respuestas: RespuestaOficina[], ahoraIso: string): PlanApp {
  const f = leerFormulario(g.formulario);
  const demoras = (g.demoras ?? []) as Demora[];
  const r = revisar(f, ahoraIso);
  const vigente = eobtVigente(f, demoras);
  const base = resumenPlanApp(g);
  // `completo` de la base puede venir viejo: manda la revisión de hoy.
  const estado: EstadoPlan = base.estado === "listo" || base.estado === "borrador" ? (r.completo ? "listo" : "borrador") : base.estado;
  const abierto = estado === "listo" || estado === "presentado" || estado === "borrador";
  const h = horariosDelPlan(f, demoras);
  const pre = prefillDesdePlan(f, demoras);
  return {
    ...base,
    estado,
    // La salida vigente (con la última demora), no la del formulario.
    salidaArgentina: textoArgentina(vigente?.dof ?? null, vigente?.eobt ?? null),
    salidaUtc: textoUtc(vigente?.dof ?? null, vigente?.eobt ?? null),
    completo: r.completo,
    porcentaje: r.porcentaje,
    errores: r.errores,
    avisos: r.avisos,
    fpl: r.completo ? mensajeFpl(planConDemoras(r.plan, demoras)) : null,
    ruta: f.ruta,
    nivel: f.nivel,
    velocidad: f.velocidad,
    eet: f.eet,
    autonomia: f.autonomia,
    personas: f.personas,
    demoras: demoras.length,
    puedeDemorar: estado === "presentado" && demoras.length < MAXIMO_DEMORAS,
    puedeCancelar: estado === "presentado",
    puedeMandar: abierto && estado !== "presentado" && r.completo,
    preguntarSiVolo: estado === "presentado" && Boolean(h) && preguntarSiVolo(f, demoras, ahoraIso),
    mapa: planAlMapa(g.formulario, g.aircraft_id),
    registrar: pre ? { aircraftId: pre.aircraft_id ?? null, ruta: pre.route ?? null, fecha: pre.date ?? null } : null,
    envios: (g.envios ?? [])
      .filter((e) => e.modo === "aro")
      .map((e) => ({ tipo: (e.tipo ?? "fpl").toUpperCase(), a: e.a, hora: isoArgentina(e.at) })),
    respuestas: respuestas.map((x) => ({
      de: x.de,
      asunto: x.asunto,
      texto: x.texto,
      clasificacion: x.clasificacion,
      hora: isoArgentina(x.recibido_at),
    })),
  };
}
