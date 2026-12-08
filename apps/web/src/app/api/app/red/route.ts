import { NextResponse, type NextRequest } from "next/server";
import { normalizarHandle, urlPerfil } from "@/lib/handle";
import { leerPublicaciones } from "@/lib/publicaciones-servidor";
import { perfilApp, publicacionApp } from "@/lib/red-app";
import { error, faltaElToken, leerJson, leerResumenApp, SIN_CACHE, sinToken } from "@/lib/red-app-servidor";
import { SITIO_URL } from "@/lib/sitio";
import type { PilotoPublico } from "@/types";

/**
 * La red de pilotos para la app de iOS (plan 12, Fase 5), como `/dashboard/pilotos` de la web: el @
 * propio con su perfil (las cinco horas agregadas y los contadores, `/publico/pilotos/<@>` con la
 * sesión) y el feed (`/red/feed`), ya preparados (`lib/red-app.ts`). Con `?antes=<cursor>` devuelve
 * sólo la página siguiente del feed.
 *
 * Sin @ (`handle: null`) no hay feed: el @ se elige en la web, como en el alta.
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  const antes = req.nextUrl.searchParams.get("antes");

  if (antes) {
    const l = await leerPublicaciones({ tipo: "red" }, antes);
    if (!l.disponible) return error("No pudimos cargar más publicaciones.", 502);
    return NextResponse.json({ publicaciones: l.publicaciones.map(publicacionApp), siguiente: l.siguiente }, SIN_CACHE);
  }

  const r = await leerResumenApp();
  if (!r.ok) return error(r.status === 401 ? "Tu sesión venció." : "No pudimos cargar la Red.", r.status);
  const { handle, avatar_url, solicitudes_pendientes, actividad_nueva } = r.resumen;
  const base = { handle, avatarUrl: avatar_url ?? null, solicitudes: solicitudes_pendientes, actividadNueva: actividad_nueva };
  if (!handle) return NextResponse.json({ ...base, perfil: null, publicaciones: [], siguiente: null, feedDisponible: false }, SIN_CACHE);

  const h = normalizarHandle(handle);
  const [lectura, propio] = await Promise.all([
    leerPublicaciones({ tipo: "red" }),
    leerJson<PilotoPublico>(`/publico/pilotos/${encodeURIComponent(h)}`),
  ]);
  return NextResponse.json(
    {
      ...base,
      perfil: propio.datos ? perfilApp(propio.datos, true, urlPerfil(h, SITIO_URL)) : null,
      publicaciones: lectura.publicaciones.map(publicacionApp),
      siguiente: lectura.siguiente,
      feedDisponible: lectura.disponible,
    },
    SIN_CACHE,
  );
}
