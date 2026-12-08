import { NextResponse, type NextRequest } from "next/server";
import { apiFetch } from "@/lib/api";
import type { ResumenSocial } from "@/types";

/**
 * Lo común de las rutas de la red para la app de iOS (`/api/app/red`, `/api/app/actividad`,
 * `/api/app/tracker`). Sólo del server.
 *
 * Un 401 del backend vuelve como 401: la app lo usa para renovar el token una vez y reintentar
 * (`Sesion.enviarCrudo`). Cualquier otra falla es "no se pudo leer", nunca "no hay" (invariante 2).
 */

export const sinToken = (req: NextRequest) => !req.headers.get("authorization")?.startsWith("Bearer ");

export const SIN_CACHE = { headers: { "Cache-Control": "no-store" } };

export function error(texto: string, status: number) {
  return NextResponse.json({ error: texto }, { status });
}

export const faltaElToken = () => error("Falta el token", 401);
export const sesionVencida = () => error("Tu sesión venció. Volvé a entrar.", 401);

/** El @ propio y los contadores, o el status con el que falló (401 para renovar, 502 lo demás). */
export async function leerResumenApp(): Promise<{ ok: true; resumen: ResumenSocial } | { ok: false; status: number }> {
  const res = await apiFetch("/social/resumen", { cache: "no-store" });
  if (res.status === 401) return { ok: false, status: 401 };
  if (!res.ok) return { ok: false, status: 502 };
  const j = (await res.json().catch(() => null)) as ResumenSocial | null;
  if (!j) return { ok: false, status: 502 };
  return { ok: true, resumen: { handle: j.handle ?? null, avatar_url: j.avatar_url ?? null, solicitudes_pendientes: j.solicitudes_pendientes ?? 0, actividad_nueva: j.actividad_nueva ?? 0 } };
}

/** Lee el JSON de una lectura: `null` si falló (y el status, para el 401). */
export async function leerJson<T>(ruta: string): Promise<{ status: number; datos: T | null }> {
  const res = await apiFetch(ruta, { cache: "no-store" });
  if (!res.ok) return { status: res.status, datos: null };
  return { status: res.status, datos: (await res.json().catch(() => null)) as T | null };
}
