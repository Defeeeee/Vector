import { NextResponse, type NextRequest } from "next/server";
import { normalizarHandle, problemaDelHandle, urlPerfil } from "@/lib/handle";
import { leerPublicaciones } from "@/lib/publicaciones-servidor";
import { perfilApp, publicacionApp } from "@/lib/red-app";
import { error, faltaElToken, leerJson, leerResumenApp, SIN_CACHE, sinToken } from "@/lib/red-app-servidor";
import { SITIO_URL } from "@/lib/sitio";
import type { PilotoPublico } from "@/types";

/**
 * El perfil de un piloto para la app de iOS, como `/dashboard/pilotos/[handle]`: lo que se ve lo decide
 * el backend con la sesión de quien mira (horas en `null` si no puede verlas, y las publicaciones con la
 * misma regla en el RLS). Un bloqueo o un @ que no existe son el mismo 404. `?antes=` trae la página
 * siguiente de sus publicaciones.
 */
export const dynamic = "force-dynamic";

function handleDe(crudo: string): string {
  try {
    return normalizarHandle(decodeURIComponent(crudo));
  } catch {
    return normalizarHandle(crudo);
  }
}

export async function GET(req: NextRequest, { params }: { params: Promise<{ handle: string }> }) {
  if (sinToken(req)) return faltaElToken();
  const handle = handleDe((await params).handle);
  if (problemaDelHandle(handle)) return error("Ese piloto no existe.", 404);

  const antes = req.nextUrl.searchParams.get("antes");
  if (antes) {
    const l = await leerPublicaciones({ tipo: "piloto", handle }, antes);
    if (!l.disponible) return error("No pudimos cargar más publicaciones.", 502);
    return NextResponse.json({ publicaciones: l.publicaciones.map(publicacionApp), siguiente: l.siguiente }, SIN_CACHE);
  }

  const [piloto, resumen] = await Promise.all([
    leerJson<PilotoPublico>(`/publico/pilotos/${encodeURIComponent(handle)}`),
    leerResumenApp(),
  ]);
  if (piloto.status === 401) return error("Tu sesión venció.", 401);
  if (piloto.status === 404) return error("Ese piloto no existe.", 404);
  if (!piloto.datos) return error(`No pudimos cargar el perfil de @${handle}.`, 502);

  const tieneHandle = resumen.ok && !!resumen.resumen.handle;
  const perfil = perfilApp(piloto.datos, tieneHandle, urlPerfil(piloto.datos.handle, SITIO_URL));
  const lectura = perfil.horas != null ? await leerPublicaciones({ tipo: "piloto", handle: piloto.datos.handle }) : null;
  return NextResponse.json(
    {
      perfil,
      publicaciones: lectura?.publicaciones.map(publicacionApp) ?? [],
      siguiente: lectura?.siguiente ?? null,
      publicacionesDisponibles: lectura ? lectura.disponible : true,
    },
    SIN_CACHE,
  );
}
