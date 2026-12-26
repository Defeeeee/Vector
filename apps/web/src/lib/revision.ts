/**
 * «Que la revise mi instructor» (migración 062 del backend): la parte pura.
 *
 * El alumno manda su navegación desde el Mapa de la app con un link (`/revisar/<token>`). Quien lo abre, sin
 * cuenta, la ve y comenta un punto, un tramo o un lugar del mapa. Qué sale lo impone el backend
 * (`services/revisiones.py`, `vista_publica`): nombre de pila, ruta y cuentas, el tipo de avión. **Nunca** la
 * matrícula ni nada de la bitácora.
 *
 * **"Vista" no es una aprobación**: nadie verifica quién abrió el link, y la pantalla lo dice.
 */

export interface PuntoNav { codigo: string; nombre: string; lat: number; lon: number }
/** Del punto `i` al `i + 1`. Lo que la app no sabía va en `null`. */
export interface TramoNav {
  nm: number; rumbo: number; magnetico: boolean;
  viento_de: number | null; viento_kt: number | null;
  gs: number | null; minutos: number | null; litros: number | null;
}
export interface DatosNavegacion {
  puntos: PuntoNav[]; tramos: TramoNav[]; altitud_ft: number;
  salida: string | null; avion_tipo: string | null; tas_kt: number | null; consumo_lph: number | null; alternativa: string | null;
}
export interface ComentarioRevision {
  id: string; autor: "alumno" | "revisor"; nombre: string; texto: string;
  ancla: string | null; lat: number | null; lon: number | null;
  version: number; resuelto_at: string | null; created_at: string;
}
export interface RevisionPublica {
  nombre: string; datos: DatosNavegacion; nota: string; version: number;
  visto_at: string | null; visto_por: string | null; updated_at: string; vence_at: string;
  comentarios: ComentarioRevision[];
}

/** De qué habla un comentario: con el lugar, para dibujarlo en el mapa. */
export interface Ancla { texto: string | null; lat: number; lon: number }

export const LARGO_COMENTARIO = 600;
export const LARGO_NOMBRE = 40;

export function nombreCorto(p: PuntoNav): string {
  return p.codigo.includes("/") ? p.nombre || "Punto" : p.codigo;
}

export const anclaDePunto = (p: PuntoNav): Ancla => ({ texto: nombreCorto(p).slice(0, 60), lat: p.lat, lon: p.lon });

/** El tramo que sale del punto `i`, anclado a un tercio: en el medio el mapa lleva el rumbo, y el número lo tapaba. */
export function anclaDeTramo(d: DatosNavegacion, i: number): Ancla | null {
  const a = d.puntos[i], b = d.puntos[i + 1];
  if (!a || !b) return null;
  return { texto: `${nombreCorto(a)} → ${nombreCorto(b)}`.slice(0, 60), lat: a.lat + (b.lat - a.lat) * 0.32, lon: a.lon + (b.lon - a.lon) * 0.32 };
}

/** Con un tramo sin dato, ese total no se da: sería menos de lo que es (invariante 2). */
export function totales(t: TramoNav[]): { nm: number; minutos: number | null; litros: number | null } {
  const suma = (k: "minutos" | "litros") => (t.length > 0 && t.every((x) => x[k] !== null) ? t.reduce((s, x) => s + x[k]!, 0) : null);
  return { nm: t.reduce((s, x) => s + x.nm, 0), minutos: suma("minutos"), litros: suma("litros") };
}

const DOS = (n: number) => String(n).padStart(2, "0");

/** "26/12 14:05", hora argentina, sin `toLocaleString` (invariante 1). */
export function diaYHora(iso: string | null): string | null {
  const t = iso ? Date.parse(iso) : NaN;
  if (Number.isNaN(t)) return null;
  const d = new Date(t - 3 * 3600_000);
  return `${DOS(d.getUTCDate())}/${DOS(d.getUTCMonth() + 1)} ${DOS(d.getUTCHours())}:${DOS(d.getUTCMinutes())}`;
}

/** 0:52, 1:07. */
export function horasYMinutos(min: number | null): string {
  if (min === null) return "—";
  const m = Math.round(min);
  return `${Math.floor(m / 60)}:${DOS(m % 60)}`;
}

export const rumbo = (r: number) => `${String(Math.round(r) % 360).padStart(3, "0")}°`;

/** Los comentarios con lugar, con el número que llevan en el mapa y en la lista. */
export function numerados(c: ComentarioRevision[]): (ComentarioRevision & { numero: number })[] {
  return c.map((x, i) => ({ ...x, numero: i + 1 }));
}

export type PedidoRevision =
  | { accion: "comentar"; cuerpo: { nombre: string; texto: string; ancla: string | null; lat: number | null; lon: number | null } }
  | { accion: "visto"; cuerpo: { nombre: string; version: number } };

/** Lo que manda la página, leído a mano: se reenvía sólo esto. `null` si no sirve. */
export function leerPedido(j: unknown): PedidoRevision | null {
  if (!j || typeof j !== "object") return null;
  const o = j as Record<string, unknown>;
  const nombre = typeof o.nombre === "string" ? o.nombre.trim() : "";
  if (!nombre || nombre.length > LARGO_NOMBRE) return null;
  if (o.accion === "visto") return Number.isInteger(o.version) ? { accion: "visto", cuerpo: { nombre, version: o.version as number } } : null;
  if (o.accion !== "comentar") return null;
  const texto = typeof o.texto === "string" ? o.texto.trim() : "";
  if (!texto || texto.length > LARGO_COMENTARIO) return null;
  const ancla = typeof o.ancla === "string" && o.ancla.trim() ? o.ancla.trim().slice(0, 60) : null;
  const num = (v: unknown, tope: number) => (typeof v === "number" && Number.isFinite(v) && Math.abs(v) <= tope ? v : null);
  const lat = num(o.lat, 90), lon = num(o.lon, 180);
  const lugar = lat !== null && lon !== null;
  return { accion: "comentar", cuerpo: { nombre, texto, ancla, lat: lugar ? lat : null, lon: lugar ? lon : null } };
}
