import { conArroba } from "@/lib/handle";
import { estadoDeSeguidor, rotuloDeSeguidor, type Seguidor } from "@/lib/seguidores";
import { ROTULO_DE_ORIGEN, rotuloDeSalida, trayectoDeActivo, type SeguimientoActivo } from "@/lib/seguimientos-activos";
import { detalleDeVistas } from "@/lib/seguimiento";
import { iniciales } from "@/lib/social";
import type {
  AutorPublicacion,
  Comentario,
  EventoActividad,
  HorasPublicas,
  PilotoPublico,
  PilotoResumen,
  Publicacion,
  RelacionSocial,
  Visibilidad,
} from "@/types";

/**
 * La red, la Actividad y Vector Tracker **ya armados para la app de iOS** (`/api/app/red`,
 * `/api/app/actividad`, `/api/app/tracker`). Lo puro.
 *
 * - **La app no escribe fechas ni textos de estado**: "hace 5 min", "Sale a las 13:30 (16:30Z)", "Ana
 *   entró" y "1 te está mirando ahora" bajan escritos acá, con el reloj del server (invariante 1), con
 *   las mismas funciones que usa la web.
 * - **De la red sale lo mismo que en la web** (invariante 14): el chip del vuelo es la copia que guardó
 *   el backend al publicar (`resumen_de_vuelo`), sin matrícula ni horas; acá sólo se lo pone en una línea.
 *   Ningún `user_id`: los pilotos van por su @.
 */

export interface AutorApp {
  handle: string;
  nombre: string;
  licencia: string | null;
  avatarUrl: string | null;
  iniciales: string;
}

export interface VueloApp {
  /** "SADF → SAAR", como la publicó el backend. */
  ruta: string | null;
  /** "1.2 h · Cessna 152 · 12 sep 2026": lo que prendió el autor, en una línea. */
  datos: string | null;
  /** Los aeródromos de la ruta, ubicados por el server (`puntos_mapa`). */
  puntos: { codigo: string; lat: number; lon: number }[];
  /** La forma del recorrido ADS-B, si la publicó: lat y lon, sin horas ni altura. */
  recorrido: [number, number][];
}

export interface PublicacionApp {
  id: string;
  autor: AutorApp;
  texto: string | null;
  fotos: { url: string; ancho: number; alto: number }[];
  vuelo: VueloApp | null;
  aplausos: number;
  aplaudida: boolean;
  comentarios: number;
  esMia: boolean;
  fecha: string;
  fechaCompleta: string;
}

export interface ComentarioApp {
  id: string;
  autor: AutorApp;
  texto: string;
  puedeBorrar: boolean;
  fecha: string;
}

/** Lo que el botón de seguir hace al tocarlo, según la relación. `null`: no hay botón. */
export type AccionSeguir = "seguir" | "dejar-de-seguir" | "desbloquear";

export interface BotonSeguirApp {
  texto: string;
  accion: AccionSeguir;
  /** Pedir confirmación antes (dejar de seguir: puede costar volver a pedir permiso). */
  confirmar: string | null;
  /** Se dibuja como botón principal (seguir) o secundario (siguiendo, pendiente, bloqueado). */
  principal: boolean;
}

export interface PilotoApp extends AutorApp {
  visibilidad: Visibilidad;
  relacion: RelacionSocial;
  boton: BotonSeguirApp | null;
}

export interface PerfilApp extends PilotoApp {
  bio: string | null;
  seguidores: number;
  siguiendo: number;
  /** `null` si quien mira no puede verlas: no es lo mismo que cero horas (invariante 2). */
  horas: HorasPublicas | null;
  /** Por qué no se ven las horas ni lo publicado, si no se ven. */
  privado: { titulo: string; mensaje: string } | null;
  /** El link para compartir (`/u/<handle>`). */
  link: string;
}

export interface EventoApp {
  tipo: EventoActividad["tipo"];
  piloto: AutorApp;
  /** "empezó a seguirte.", "comentó tu publicación:". */
  frase: string;
  /** El comentario o el comienzo de la publicación aplaudida. */
  cita: string | null;
  nuevo: boolean;
  fecha: string;
}

const texto = (v: unknown): string | null => (typeof v === "string" && v.trim() ? v : null);

export function autorApp(a: Pick<AutorPublicacion, "handle" | "nombre_visible" | "licencia" | "avatar_url">): AutorApp {
  const nombre = a.nombre_visible || conArroba(a.handle);
  return {
    handle: a.handle,
    nombre,
    licencia: texto(a.licencia),
    avatarUrl: texto(a.avatar_url),
    iniciales: iniciales(a.nombre_visible || a.handle),
  };
}

/** Como mucho tantos puntos del recorrido: el teléfono dibuja una línea, no necesita cada posición. */
export const PUNTOS_MAX_RECORRIDO = 200;

/** Uno de cada tantos, siempre con el primero y el último. */
export function achicarRecorrido(p: [number, number, number][] | undefined | null, max = PUNTOS_MAX_RECORRIDO): [number, number][] {
  const validos = (p ?? []).filter((x) => Array.isArray(x) && Number.isFinite(x[0]) && Number.isFinite(x[1]));
  if (validos.length <= max) return validos.map((x) => [x[0], x[1]]);
  const paso = (validos.length - 1) / (max - 1);
  const salida: [number, number][] = [];
  for (let i = 0; i < max; i++) {
    const x = validos[Math.round(i * paso)];
    salida.push([x[0], x[1]]);
  }
  return salida;
}

/** La línea del chip, igual que `ChipVuelo` de la web: duración, tipo de avión y fecha, lo que haya. */
export function vueloApp(v: Publicacion["vuelo"]): VueloApp | null {
  if (!v) return null;
  const datos = [
    typeof v.duracion === "number" ? `${v.duracion.toFixed(1)} h` : null,
    texto(v.aeronave),
    texto(v.fecha_texto) ?? texto(v.fecha),
  ].filter(Boolean);
  const recorrido = achicarRecorrido(v.recorrido?.p);
  const ruta = texto(v.ruta);
  if (!ruta && datos.length === 0 && recorrido.length === 0) return null;
  return {
    ruta,
    datos: datos.length > 0 ? datos.join(" · ") : null,
    puntos: (v.puntos_mapa ?? []).map((p) => ({ codigo: p.codigo, lat: p.lat, lon: p.lon })),
    recorrido,
  };
}

/** Una publicación ya preparada por `prepararPublicaciones` (con `fecha_texto` del server). */
export function publicacionApp(p: Publicacion): PublicacionApp {
  return {
    id: p.id,
    autor: autorApp(p.autor),
    texto: texto(p.texto),
    fotos: (p.fotos ?? []).map((f) => ({ url: f.url, ancho: f.ancho || 1, alto: f.alto || 1 })),
    vuelo: vueloApp(p.vuelo),
    aplausos: p.aplausos ?? 0,
    aplaudida: !!p.aplaudida,
    comentarios: p.comentarios ?? 0,
    esMia: !!p.es_mia,
    fecha: p.fecha_texto ?? "",
    fechaCompleta: p.fecha_titulo ?? "",
  };
}

export function comentarioApp(c: Comentario): ComentarioApp {
  return { id: c.id, autor: autorApp(c.autor), texto: c.texto, puedeBorrar: !!c.puede_borrar, fecha: c.fecha_texto ?? "" };
}

/**
 * El botón de seguir, con los textos de `BotonSeguir` de la web. Sin @ propio no se sigue a nadie (el
 * otro no sabría quién es): `null`, y la pantalla lo dice.
 */
export function botonSeguir(relacion: RelacionSocial, visibilidad: Visibilidad, handle: string, tieneHandle: boolean): BotonSeguirApp | null {
  if (relacion === "propio" || relacion === "anonimo" || !tieneHandle) return null;
  if (relacion === "bloqueado") return { texto: "Desbloquear", accion: "desbloquear", confirmar: null, principal: false };
  if (relacion === "siguiendo") {
    return { texto: "Siguiendo", accion: "dejar-de-seguir", confirmar: `¿Dejar de seguir a ${conArroba(handle)}?`, principal: false };
  }
  if (relacion === "pendiente") return { texto: "Solicitud enviada", accion: "dejar-de-seguir", confirmar: null, principal: false };
  return { texto: visibilidad === "publico" ? "Seguir" : "Pedir para seguir", accion: "seguir", confirmar: null, principal: true };
}

export function pilotoApp(p: PilotoResumen, tieneHandle: boolean): PilotoApp {
  return {
    ...autorApp(p),
    visibilidad: p.visibilidad,
    relacion: p.relacion,
    boton: botonSeguir(p.relacion, p.visibilidad, p.handle, tieneHandle),
  };
}

/** El perfil de un piloto (o el propio), con lo que dice la web cuando no se ve. */
export function perfilApp(p: PilotoPublico, tieneHandle: boolean, link: string): PerfilApp {
  const privado =
    p.horas != null
      ? null
      : p.relacion === "bloqueado"
        ? { titulo: "Bloqueado", mensaje: `Bloqueaste a ${conArroba(p.handle)}: no ve tu perfil ni lo que publicás, y vos no ves lo suyo.` }
        : p.relacion === "pendiente"
          ? { titulo: "Perfil privado", mensaje: "Tu solicitud está pendiente. Cuando la acepte, vas a ver sus horas y lo que publica." }
          : { titulo: "Perfil privado", mensaje: `Seguí a ${conArroba(p.handle)} para ver sus horas y lo que publica.` };
  return {
    ...pilotoApp(p, tieneHandle),
    bio: texto(p.bio),
    seguidores: p.seguidores ?? 0,
    siguiendo: p.siguiendo ?? 0,
    horas: p.horas ?? null,
    privado,
    link,
  };
}

const FRASES: Record<EventoActividad["tipo"], string> = {
  seguidor: "empezó a seguirte.",
  solicitud: "te pidió seguirte.",
  aplauso: "aplaudió tu publicación.",
  comentario: "comentó tu publicación:",
};

/** Un evento ya preparado por `prepararEventos`, con la frase de `ListaActividad`. */
export function eventoApp(e: EventoActividad): EventoApp {
  return {
    tipo: e.tipo,
    piloto: autorApp(e.piloto),
    frase: FRASES[e.tipo] ?? "",
    cita: (e.tipo === "comentario" || e.tipo === "aplauso") && texto(e.texto) ? (e.texto as string) : null,
    nuevo: !!e.nuevo,
    fecha: e.fecha_texto ?? "",
  };
}

// ---------------------------------------------------------------------------
// Vector Tracker
// ---------------------------------------------------------------------------

export interface SeguidorApp {
  id: string;
  /** "Mamá", el nombre de quien entró o "Invitación sin nombre". */
  rotulo: string;
  apodo: string | null;
  /** "Ana entró", "Todavía no entró", "El link venció". */
  estado: string;
  vinculado: boolean;
  /** El link de invitación mientras está pendiente (y no venció). */
  link: string | null;
  vencida: boolean;
  /** "Vence el 22/11", escrito en el server. */
  vence: string | null;
}

export interface CompartidoApp {
  id: string;
  /** El link público: `tracker.vectoraero.ar/seguir/<token>`. */
  url: string;
  trayecto: string;
  origen: string;
  salida: string | null;
  vistas: string | null;
  avionTipo: string | null;
  /** Los seguidores que lo ven en el tracker. */
  asignados: string[];
}

export function seguidorApp(s: Seguidor): SeguidorApp {
  return {
    id: s.id,
    rotulo: rotuloDeSeguidor(s),
    apodo: s.apodo,
    estado: estadoDeSeguidor(s),
    vinculado: s.vinculado,
    link: s.vencida ? null : s.link,
    vencida: s.vencida,
    vence: !s.vinculado && !s.vencida && s.venceTexto ? `Vence el ${s.venceTexto}` : null,
  };
}

/** Un vuelo compartido, con sus textos escritos contra `ahoraIso` (la hora del server). */
export function compartidoApp(s: SeguimientoActivo, url: string, ahoraIso: string): CompartidoApp {
  return {
    id: s.id,
    url,
    trayecto: trayectoDeActivo(s),
    origen: ROTULO_DE_ORIGEN[s.origen],
    salida: rotuloDeSalida(s, ahoraIso),
    vistas: detalleDeVistas({ mirandoAhora: s.mirandoAhora, vistosTotal: s.vistosTotal, ultimaVistaAt: s.ultimaVistaAt, ahora: s.ahora || ahoraIso }),
    avionTipo: s.avionTipo,
    asignados: s.seguidorIds,
  };
}
