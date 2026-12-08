import type { Aircraft, AperturaPPA, FlightPack, Logbook, PilotDocument, Profile } from "@/types";
import { esAlumno, OPCIONES_LICENCIA } from "@/lib/licencias";
import { APERTURA_PPA_VACIA, aperturaDelAlumno } from "@/lib/apertura-alumno";
import type { OpeningBalanceInput } from "@/actions/logbook";

/**
 * El Hangar para la app de iOS (Fase 5 del plan 12), ya armado: lo mismo que muestra
 * `/dashboard/settings` (el perfil, el CMA, los aviones, los libros o las horas de antes del
 * alumno y los packs), con las fechas escritas en el server (invariante 1) y lo que no ve el
 * alumno ya sacado (`lib/licencias.ts`). La app dibuja y manda; las escrituras son las mismas
 * server actions de la web (`/api/app/hangar`, POST).
 *
 * Puro: los datos llegan leídos del backend.
 */

const MESES = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];

/** "2027-05-10" → "10 may 2027", sin pasar por `Date` (invariante 1). Vacío si no es una fecha. */
export function fechaEscrita(iso: string | null | undefined): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso ?? "");
  if (!m) return "";
  const mes = MESES[Number(m[2]) - 1];
  return mes ? `${Number(m[3])} ${mes} ${m[1]}` : "";
}

/** Días entre dos fechas `AAAA-MM-DD` (positivo si `hasta` es después). */
function diasEntre(desde: string, hasta: string): number {
  return Math.round((Date.parse(`${hasta.slice(0, 10)}T00:00:00Z`) - Date.parse(`${desde.slice(0, 10)}T00:00:00Z`)) / 86_400_000);
}

/** Las categorías del formulario del avión (`AircraftForm`), en el mismo orden. */
export const CATEGORIAS_AVION = [
  { valor: "MONT-T", etiqueta: "MONT-T (Monomotor Terrestre)" },
  { valor: "MULT-T", etiqueta: "MULT-T (Multimotor Terrestre)" },
  { valor: "MONT-H", etiqueta: "MONT-H (Monomotor Hidroavión)" },
  { valor: "MULT-H", etiqueta: "MULT-H (Multimotor Hidroavión)" },
];

export interface AvionApp {
  id: string;
  matricula: string;
  modelo: string;
  icao: string;
  categoria: string;
  simulador: boolean;
  tas: number | null;
  consumo: number | null;
  tanque: number | null;
  potencia: number | null;
  /** Lo agregamos solo desde el libro importado y faltan el tipo OACI y la categoría (migración 059). */
  incompleto: boolean;
  /** El nombre de la checklist asignada (migración 054), si hay. */
  checklist: string | null;
}

/** Las horas de antes de un libro, con las claves de `OpeningBalanceInput`. */
export type AperturaLibro = Required<OpeningBalanceInput>;

export interface LibroApp {
  id: string;
  nombre: string;
  descripcion: string | null;
  principal: boolean;
  vuelos: number | null;
  renglones: number;
  apertura: AperturaLibro;
  /** Los tiempos de vuelo de la apertura, sumados como en `openingTotal` (sin instrumentos ni capota). */
  totalApertura: number;
}

export interface PackApp {
  id: string;
  nombre: string;
  total: number;
  restan: number;
  activo: boolean;
  avionIds: string[];
  matriculas: string;
  /** `AAAA-MM-DD` para el selector, y escrita. */
  inicio: string | null;
  inicioTexto: string;
}

export interface HangarApp {
  alumno: boolean;
  perfil: {
    id: string | null;
    nombre: string;
    apellido: string;
    licencia: string;
    licenciaNumero: string | null;
    legajo: string | null;
    fechaPpa: string | null;
    fechaPpaTexto: string;
    /**
     * Si al dejar de ser alumno se pide la fecha de la PPA (`ProfileForm`: era alumno, o ya la
     * tiene cargada). La app la muestra cuando la licencia escrita deja de ser de alumno.
     */
    pideFechaPpa: boolean;
  };
  cma: { vence: string; venceTexto: string; tono: "ok" | "aviso" | "mal"; detalle: string } | null;
  aviones: AvionApp[];
  /** Matrículas de los aviones incompletos (`AvionesIncompletos`), para la banda de arriba. */
  incompletos: string[];
  /** `null` para el alumno: no lleva libro (`lib/licencias.ts`). */
  libros: LibroApp[] | null;
  /** Sólo el alumno: sus horas de antes con el desglose de la PPA (`HorasDeAntesAlumno`). */
  horasDeAntes: AperturaPPA | null;
  packs: PackApp[];
  opcionesLicencia: { valor: string; etiqueta: string }[];
  categorias: { valor: string; etiqueta: string }[];
}

const num = (v: unknown): number | null => (typeof v === "number" && Number.isFinite(v) ? v : null);
const cero = (v: unknown): number => num(v) ?? 0;

export function aperturaDeLibro(l: Logbook): AperturaLibro {
  return {
    landings: cero(l.opening_landings),
    pic_day_loc: cero(l.opening_pic_day_loc),
    pic_day_tra: cero(l.opening_pic_day_tra),
    pic_night_loc: cero(l.opening_pic_night_loc),
    pic_night_tra: cero(l.opening_pic_night_tra),
    sic_day_loc: cero(l.opening_sic_day_loc),
    sic_day_tra: cero(l.opening_sic_day_tra),
    sic_night_loc: cero(l.opening_sic_night_loc),
    sic_night_tra: cero(l.opening_sic_night_tra),
    imc_pil: cero(l.opening_imc_pil),
    imc_cop: cero(l.opening_imc_cop),
    capota: cero(l.opening_capota),
  };
}

/** Lo mismo que `openingTotal` de `OpeningBalanceFields`: sólo los ocho tiempos de vuelo. */
const TIEMPOS: (keyof AperturaLibro)[] = ["pic_day_loc", "pic_night_loc", "pic_day_tra", "pic_night_tra", "sic_day_loc", "sic_night_loc", "sic_day_tra", "sic_night_tra"];
export function totalDeApertura(a: AperturaLibro): number {
  return Math.round(TIEMPOS.reduce((t, k) => t + (Number(a[k]) || 0), 0) * 10) / 10;
}

/** El CMA, como lo cuenta `pilotStatus`: vencido en rojo, a menos de 30 días en amarillo. */
export function estadoCma(cma: PilotDocument | undefined, todayIso: string): HangarApp["cma"] {
  if (!cma?.expiry_date) return null;
  const vence = cma.expiry_date.slice(0, 10);
  const dias = diasEntre(todayIso, vence);
  const detalle = dias < 0 ? "Vencido" : dias === 0 ? "Vence hoy" : dias === 1 ? "Vence mañana" : `Faltan ${dias} días`;
  return { vence, venceTexto: fechaEscrita(vence), tono: dias < 0 ? "mal" : dias <= 30 ? "aviso" : "ok", detalle };
}

export function armarHangar(d: {
  perfil: Profile | null;
  aviones: Aircraft[];
  packs: FlightPack[];
  documentos: PilotDocument[];
  libros: Logbook[];
  checklists: { id: string; nombre: string }[];
  todayIso: string;
}): HangarApp {
  const p = d.perfil;
  const alumno = esAlumno(p?.license_type);
  const licencia = p?.license_type && p.license_type !== "-" ? p.license_type : "";
  const matricula = (id: string) => d.aviones.find((a) => a.id === id)?.registration;

  const aviones: AvionApp[] = d.aviones.map((a) => ({
    id: a.id,
    matricula: a.registration,
    modelo: a.type ?? "",
    icao: a.icao ?? "",
    categoria: a.type_acft ?? "",
    simulador: a.is_simulator === true,
    tas: num(a.cruise_tas_kt),
    consumo: num(a.fuel_burn_lph),
    tanque: num(a.fuel_capacity_l),
    potencia: num(a.potencia_hp),
    // La misma regla de `avionesIncompletos`: ausente es completo; un simulador no tiene tipo OACI.
    incompleto: a.datos_completos === false && !a.is_simulator,
    checklist: d.checklists.find((c) => c.id === a.checklist_id)?.nombre ?? null,
  }));

  const libros: LibroApp[] = d.libros.map((l) => {
    const apertura = aperturaDeLibro(l);
    return {
      id: l.id,
      nombre: l.name,
      descripcion: l.description ?? null,
      principal: l.is_default,
      vuelos: num(l.flight_count),
      renglones: num(l.renglones_por_hoja) ?? 15,
      apertura,
      totalApertura: totalDeApertura(apertura),
    };
  });

  // El alumno guarda sus horas de antes en su libro por defecto (o en uno nuevo): `HorasDeAntesAlumno`.
  const libroDelAlumno = d.libros.find((l) => l.is_default) ?? d.libros[0] ?? null;

  return {
    alumno,
    perfil: {
      id: p?.id ?? null,
      nombre: p?.first_name ?? "",
      apellido: p?.last_name ?? "",
      licencia,
      licenciaNumero: alumno ? null : p?.licencia_numero ?? null,
      legajo: alumno ? null : p?.legajo ?? null,
      fechaPpa: p?.fecha_ppa?.slice(0, 10) ?? null,
      fechaPpaTexto: fechaEscrita(p?.fecha_ppa),
      pideFechaPpa: alumno || !!p?.fecha_ppa,
    },
    cma: estadoCma(d.documentos.find((doc) => doc.kind === "cma"), d.todayIso),
    aviones,
    incompletos: aviones.filter((a) => a.incompleto).map((a) => a.matricula),
    libros: alumno ? null : libros,
    horasDeAntes: alumno ? (libroDelAlumno ? aperturaDelAlumno([libroDelAlumno]) : APERTURA_PPA_VACIA) : null,
    packs: d.packs.map((k) => ({
      id: k.id,
      nombre: k.name,
      total: cero(k.total_hours),
      restan: Math.round(cero(k.remaining_hours) * 10) / 10,
      activo: k.is_active,
      avionIds: k.aircraft_ids ?? [],
      matriculas: (k.aircraft_ids ?? []).map(matricula).filter(Boolean).join(", "),
      inicio: k.start_date ? k.start_date.slice(0, 10) : null,
      inicioTexto: fechaEscrita(k.start_date),
    })),
    opcionesLicencia: OPCIONES_LICENCIA,
    categorias: CATEGORIAS_AVION,
  };
}

/* ------------------------------------------------------------ lo que manda la app --- */

const texto = (v: unknown, max = 120): string => (typeof v === "string" ? v.trim().slice(0, max) : "");
const numeroTexto = (v: unknown): string => (typeof v === "number" && Number.isFinite(v) ? String(v) : typeof v === "string" ? v.trim() : "");
const esFecha = (v: unknown): v is string => typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v);

/**
 * El formulario de `ProfileForm` armado con lo que manda la app, para `updateProfile`. El número
 * de licencia y el legajo sólo si no es alumno (al alumno no se le muestran y mandarlos vacíos
 * borraría lo que tuviera); la fecha de la PPA, sólo cuando el formulario de la web la pediría.
 * Sin WhatsApp: la app no lo edita, y sin el campo `updateProfile` no lo toca.
 */
export function formularioDePerfil(actual: Pick<Profile, "id" | "license_type" | "fecha_ppa">, pedido: Record<string, unknown>): FormData | { error: string } {
  const nombre = texto(pedido.nombre, 80);
  const apellido = texto(pedido.apellido, 80);
  const licencia = texto(pedido.licencia, 30).toUpperCase();
  if (!nombre || !apellido) return { error: "Faltan el nombre o el apellido." };
  const alumno = esAlumno(licencia);
  const pideFecha = (esAlumno(actual.license_type) && !alumno) || (!!actual.fecha_ppa && !alumno);
  const f = new FormData();
  f.set("id", actual.id);
  f.set("first_name", nombre);
  f.set("last_name", apellido);
  f.set("license_type", licencia);
  if (!alumno) {
    f.set("licencia_numero", texto(pedido.licenciaNumero, 30));
    f.set("legajo", texto(pedido.legajo, 30));
  }
  if (pideFecha) {
    if (!esFecha(pedido.fechaPpa)) return { error: "Falta la fecha en que rendiste la PPA." };
    f.set("fecha_ppa", pedido.fechaPpa);
  }
  return f;
}

/** La fecha del CMA, si viene y es una fecha. */
export function fechaDeCma(pedido: Record<string, unknown>): string | null {
  return esFecha(pedido.cmaVence) ? pedido.cmaVence : null;
}

/**
 * El formulario de `AircraftForm` (o de la edición de `AircraftCard`) para `addAircraft` y
 * `updateAircraft`. **Van todos los campos**: `updateAircraft` manda todo al backend, y uno que
 * falte quedaría en blanco. La app manda lo que leyó más lo que cambió.
 */
export function formularioDeAvion(pedido: Record<string, unknown>, id?: string): FormData | { error: string } {
  const matricula = texto(pedido.matricula, 20).toUpperCase();
  if (!matricula) return { error: "Falta la matrícula." };
  const categoria = texto(pedido.categoria, 20);
  const f = new FormData();
  if (id) f.set("id", id);
  f.set("registration", matricula);
  f.set("type", texto(pedido.modelo, 80));
  f.set("icao", texto(pedido.icao, 10).toUpperCase());
  f.set("type_acft", categoria || "MONT-T");
  // El par hidden + checkbox de `CampoSimulador`: `marcadoComoSimulador` busca un "true".
  f.append("is_simulator", "false");
  if (pedido.simulador === true) f.append("is_simulator", "true");
  f.set("cruise_tas_kt", numeroTexto(pedido.tas));
  f.set("fuel_burn_lph", numeroTexto(pedido.consumo));
  f.set("fuel_capacity_l", numeroTexto(pedido.tanque));
  f.set("potencia_hp", numeroTexto(pedido.potencia));
  return f;
}

/** El formulario de `FlightPackForm` / `FlightPackCard` para `createFlightPack` y `updateFlightPack`. */
export function formularioDePack(pedido: Record<string, unknown>, id?: string): FormData | { error: string } {
  const nombre = texto(pedido.nombre, 80);
  const total = typeof pedido.total === "number" ? pedido.total : Number(pedido.total);
  if (!nombre) return { error: "Ponele un nombre al pack." };
  if (!Number.isFinite(total) || total <= 0) return { error: "Las horas del pack van en positivo." };
  const f = new FormData();
  if (id) f.set("id", id);
  f.set("name", nombre);
  f.set("total_hours", String(total));
  for (const a of Array.isArray(pedido.avionIds) ? pedido.avionIds : []) if (typeof a === "string") f.append("aircraft_ids", a);
  f.set("start_date", esFecha(pedido.inicio) ? pedido.inicio : "");
  if (id) f.set("is_active", pedido.activo === false ? "false" : "true");
  return f;
}

/** Las horas de antes de un libro, con los números que vinieron (lo que falta, en cero). */
export function aperturaDelPedido(v: unknown): AperturaLibro {
  const o = (v && typeof v === "object" ? v : {}) as Record<string, unknown>;
  const n = (k: string, entero = false) => {
    const x = Number(o[k]);
    if (!Number.isFinite(x) || x < 0) return 0;
    return entero ? Math.round(x) : Math.round(x * 10) / 10;
  };
  return {
    landings: n("landings", true),
    pic_day_loc: n("pic_day_loc"),
    pic_day_tra: n("pic_day_tra"),
    pic_night_loc: n("pic_night_loc"),
    pic_night_tra: n("pic_night_tra"),
    sic_day_loc: n("sic_day_loc"),
    sic_day_tra: n("sic_day_tra"),
    sic_night_loc: n("sic_night_loc"),
    sic_night_tra: n("sic_night_tra"),
    imc_pil: n("imc_pil"),
    imc_cop: n("imc_cop"),
    capota: n("capota"),
  };
}

/** Las horas de antes del alumno (`AperturaAlumnoFields`), como números. `revisarAperturaPPA` las revisa. */
export function aperturaPpaDelPedido(v: unknown): AperturaPPA {
  const o = (v && typeof v === "object" ? v : {}) as Record<string, unknown>;
  const n = (k: keyof AperturaPPA) => {
    const x = Number(o[k]);
    return Number.isFinite(x) ? x : 0;
  };
  return {
    doble_mando: n("doble_mando"),
    solo: n("solo"),
    solo_travesia: n("solo_travesia"),
    instruccion_nocturna: n("instruccion_nocturna"),
    aterrizajes_nocturnos: Math.round(n("aterrizajes_nocturnos")),
    travesia_larga: o.travesia_larga === true,
  };
}
