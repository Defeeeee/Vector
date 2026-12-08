import { NextRequest, NextResponse } from "next/server";
import { apiFetch } from "@/lib/api";
import { esErrorDeRedirect } from "@/lib/redirect-error";
import { addAircraft, deleteAircraft, updateAircraft } from "@/actions/flight";
import { createFlightPack, deleteFlightPack, updateFlightPack } from "@/actions/flight-pack";
import { createLogbook, deleteLogbook, updateLogbook } from "@/actions/logbook";
import { updateProfile } from "@/actions/profile";
import { upsertCmaDocument } from "@/actions/document";
import { revisarAperturaPPA } from "@/lib/apertura-alumno";
import { esAlumno } from "@/lib/licencias";
import { RENGLONES_MAX, RENGLONES_MIN } from "@/lib/libro-anac";
import {
  aperturaDelPedido,
  aperturaPpaDelPedido,
  armarHangar,
  fechaDeCma,
  formularioDeAvion,
  formularioDePack,
  formularioDePerfil,
} from "@/lib/hangar-app";
import type { Aircraft, FlightPack, Logbook, PilotDocument, Profile } from "@/types";

/**
 * El Hangar para la app de iOS (Fase 5 del plan 12): lo de `/dashboard/settings`, ya armado
 * (`lib/hangar-app.ts`), y lo que se cambia ahí, por las **mismas server actions** que la web
 * (que revalidan sus pantallas, invariante 8). La app manda su token en `Authorization` y
 * `getSessionToken` lo usa como la cookie.
 *
 * POST `{ accion, ...datos }`:
 * - `perfil`: nombre, apellido, licencia, licenciaNumero, legajo, fechaPpa y `cmaVence`.
 * - `avion` (con `id` edita, sin `id` agrega) y `avion-borrar`.
 * - `pack` (con o sin `id`) y `pack-borrar`.
 * - `libro` (con o sin `id`; nombre, descripción, renglones y `apertura`) y `libro-borrar`.
 * - `horas-alumno`: las horas de antes del alumno (`HorasDeAntesAlumno`).
 *
 * Todo se lee sin cache: se acaba de cambiar desde la misma pantalla.
 */
export const dynamic = "force-dynamic";

const FRESCO = { cache: "no-store" } as const;
const sinToken = () => NextResponse.json({ error: "Falta el token" }, { status: 401 });

async function lista<T>(res: Response): Promise<T[]> {
  if (!res.ok) return [];
  const j = await res.json().catch(() => []);
  return Array.isArray(j) ? (j as T[]) : [];
}

export async function GET(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return sinToken();
  const [perfilRes, avionesRes, packsRes, docsRes, librosRes, checklistsRes] = await Promise.all([
    apiFetch("/profiles", FRESCO),
    apiFetch("/aircraft", FRESCO),
    apiFetch("/flight-packs", FRESCO),
    apiFetch("/documents", FRESCO),
    apiFetch("/logbooks", FRESCO),
    apiFetch("/checklists", FRESCO),
  ]);
  if ([perfilRes, avionesRes, packsRes].some((r) => r.status === 401)) return NextResponse.json({ error: "Sesión vencida" }, { status: 401 });
  // Sin el perfil o los aviones no hay Hangar que mostrar: "no sé" no es "no hay" (invariante 2).
  if (!perfilRes.ok || !avionesRes.ok || !librosRes.ok) return NextResponse.json({ error: "No pudimos leer tu Hangar" }, { status: 502 });

  const hangar = armarHangar({
    perfil: (await lista<Profile>(perfilRes))[0] ?? null,
    aviones: await lista<Aircraft>(avionesRes),
    packs: await lista<FlightPack>(packsRes),
    documentos: await lista<PilotDocument>(docsRes),
    libros: await lista<Logbook>(librosRes),
    checklists: await lista<{ id: string; nombre: string }>(checklistsRes),
    todayIso: new Date().toISOString().slice(0, 10),
  });
  return NextResponse.json(hangar, { headers: { "Cache-Control": "no-store" } });
}

type Resultado = { error?: string } | { success?: boolean } | Record<string, unknown> | void | undefined;

/** Las server actions de la web devuelven `{ error }` o tiran: las dos cosas vuelven como 422 con el mensaje. */
async function correr(f: () => Promise<Resultado>, porDefecto: string): Promise<NextResponse> {
  try {
    const r = await f();
    if (r && typeof r === "object" && "error" in r && typeof r.error === "string" && r.error) {
      return NextResponse.json({ error: r.error }, { status: 422 });
    }
    return NextResponse.json({ ok: true });
  } catch (e) {
    if (esErrorDeRedirect(e)) throw e;
    const mensaje = e instanceof Error && e.message && !e.message.startsWith("Failed to") ? e.message : porDefecto;
    return NextResponse.json({ error: mensaje }, { status: 422 });
  }
}

const malo = (error: string) => NextResponse.json({ error }, { status: 400 });
const UUID_O_ID = /^[\w-]{1,64}$/;

export async function POST(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return sinToken();
  const pedido = (await req.json().catch(() => ({}))) as Record<string, unknown>;
  const id = typeof pedido.id === "string" && UUID_O_ID.test(pedido.id) ? pedido.id : undefined;

  switch (pedido.accion) {
    case "perfil": {
      const res = await apiFetch("/profiles", FRESCO);
      if (res.status === 401) return NextResponse.json({ error: "Sesión vencida" }, { status: 401 });
      const actual = (await lista<Profile>(res))[0];
      if (!actual?.id) return malo("No se encontró tu perfil.");
      const formulario = formularioDePerfil(actual, pedido);
      if (!(formulario instanceof FormData)) return malo(formulario.error);
      const cma = fechaDeCma(pedido);
      return correr(async () => {
        const r = await updateProfile(formulario);
        if (r.error) return r;
        // El CMA vive en `documents` (`upsertCmaDocument`), como en el alta.
        if (cma) return upsertCmaDocument(cma);
      }, "No se pudo guardar el perfil.");
    }

    case "avion": {
      const formulario = formularioDeAvion(pedido, id);
      if (!(formulario instanceof FormData)) return malo(formulario.error);
      return correr(() => (id ? updateAircraft(formulario) : addAircraft(formulario)), "No se pudo guardar la aeronave.");
    }
    case "avion-borrar":
      if (!id) return malo("¿Qué aeronave?");
      return correr(() => deleteAircraft(id), "No se pudo borrar la aeronave.");

    case "pack": {
      const formulario = formularioDePack(pedido, id);
      if (!(formulario instanceof FormData)) return malo(formulario.error);
      return correr(() => (id ? updateFlightPack(formulario) : createFlightPack(formulario)), "No se pudo guardar el pack.");
    }
    case "pack-borrar":
      if (!id) return malo("¿Qué pack?");
      return correr(() => deleteFlightPack(id), "No se pudo borrar el pack.");

    case "libro": {
      const nombre = typeof pedido.nombre === "string" ? pedido.nombre.trim().slice(0, 80) : "";
      if (!nombre) return malo("Ponele un nombre al libro.");
      const renglones = Number(pedido.renglones);
      const datos = {
        name: nombre,
        description: typeof pedido.descripcion === "string" ? pedido.descripcion.trim().slice(0, 200) : "",
        opening: aperturaDelPedido(pedido.apertura),
        ...(Number.isInteger(renglones) && renglones >= RENGLONES_MIN && renglones <= RENGLONES_MAX ? { renglones_por_hoja: renglones } : {}),
      };
      return correr(() => (id ? updateLogbook(id, datos) : createLogbook(datos)), "No se pudo guardar el libro.");
    }
    case "libro-borrar":
      if (!id) return malo("¿Qué libro?");
      return correr(() => deleteLogbook(id), "No se pudo borrar el libro.");

    case "horas-alumno": {
      const valor = aperturaPpaDelPedido(pedido.apertura);
      const error = revisarAperturaPPA(valor);
      if (error) return malo(error);
      const [perfilRes, librosRes] = await Promise.all([apiFetch("/profiles", FRESCO), apiFetch("/logbooks", FRESCO)]);
      if (!esAlumno((await lista<Profile>(perfilRes))[0]?.license_type)) return malo("Las horas de antes con el desglose de la PPA son del alumno piloto.");
      if (!librosRes.ok) return NextResponse.json({ error: "No pudimos leer tu libro" }, { status: 502 });
      const libros = await lista<Logbook>(librosRes);
      // Como `HorasDeAntesAlumno`: en su libro por defecto, o en uno nuevo si todavía no tiene.
      const libro = libros.find((l) => l.is_default) ?? libros[0] ?? null;
      return correr(
        () => (libro ? updateLogbook(libro.id, { apertura_ppa: valor }) : createLogbook({ name: "Mi libro", apertura_ppa: valor })),
        "No se pudieron guardar tus horas."
      );
    }

    default:
      return malo("Acción desconocida");
  }
}
