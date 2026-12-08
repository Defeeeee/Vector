import { NextResponse, type NextRequest } from "next/server";
import { marcarActividadVista } from "@/actions/social";
import { prepararEventos } from "@/lib/publicaciones-servidor";
import { eventoApp, pilotoApp } from "@/lib/red-app";
import { error, faltaElToken, leerJson, leerResumenApp, SIN_CACHE, sinToken } from "@/lib/red-app-servidor";
import type { Actividad, PilotoResumen } from "@/types";

/**
 * La Actividad para la app de iOS, como `/dashboard/pilotos/actividad`: las solicitudes para seguirte y
 * lo que pasó con lo tuyo (seguidores, aplausos y comentarios de los últimos 60 días), con la fecha y la
 * frase ya escritas.
 *
 * `GET` sólo lee (invariante 15). **Marcar lo visto es `POST`**, que la app manda cuando la pantalla
 * ya está delante, como `marcarActividadVista` desde el navegador en la web.
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  const r = await leerResumenApp();
  if (!r.ok) return error(r.status === 401 ? "Tu sesión venció." : "No pudimos cargar tu actividad.", r.status);
  const { handle, actividad_nueva } = r.resumen;
  if (!handle) return NextResponse.json({ handle: null, eventos: [], solicitudes: [], hayNuevo: false }, SIN_CACHE);

  const [actividad, solicitudes] = await Promise.all([leerJson<Actividad>("/red/actividad"), leerJson<PilotoResumen[]>("/social/solicitudes")]);
  const eventos = actividad.datos && Array.isArray(actividad.datos.eventos) ? prepararEventos(actividad.datos.eventos).map(eventoApp) : null;
  return NextResponse.json(
    {
      handle,
      // `null` es que no se pudo leer: la pantalla no dice "no hay actividad" de lo que no sabe.
      eventos,
      solicitudes: Array.isArray(solicitudes.datos) ? solicitudes.datos.map((p) => pilotoApp(p, true)) : null,
      hayNuevo: actividad_nueva > 0 || (eventos ?? []).some((e) => e.nuevo),
    },
    SIN_CACHE,
  );
}

export async function POST(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  await marcarActividadVista();
  return NextResponse.json({ ok: true });
}
