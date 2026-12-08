import { NextResponse, type NextRequest } from "next/server";
import { asignarSeguidores, invitarSeguidor, quitarSeguidor, renombrarSeguidor } from "@/actions/seguidores";
import { terminarSeguimiento } from "@/actions/seguimiento";
import { compartidoApp, seguidorApp } from "@/lib/red-app";
import { error, faltaElToken, leerJson, SIN_CACHE, sinToken } from "@/lib/red-app-servidor";
import { urlDeSeguimiento } from "@/lib/seguimiento";
import { seguidoresDeRespuesta, TEXTO_DE_INVITACION } from "@/lib/seguidores";
import { activosDeRespuesta } from "@/lib/seguimientos-activos";
import { SITIO_URL, TRACKER_URL } from "@/lib/sitio";

/**
 * Vector Tracker para la app de iOS, como «Compartir tu vuelo» de la web (`/dashboard/mapa/compartir`):
 * quiénes siguen tus vuelos (`/seguidores`, migración 056) y los vuelos que estás compartiendo
 * (`/seguimientos/activos`, migración 055), con el link público `tracker.vectoraero.ar/seguir/<token>`
 * y los textos (salida, vistas, estado de cada invitación) escritos acá con la hora del server
 * (invariante 1).
 *
 * `POST { accion }` va por las mismas server actions que la web:
 * - `invitar { apodo? }` → `{ seguidor }`, con el link de un solo uso (7 días);
 * - `renombrar { id, apodo }` (el apodo es lo único que el piloto edita de un seguidor);
 * - `quitar { id }` anula la invitación o quita al seguidor;
 * - `asignar { seguimientoId, seguidorIds }` quién ve ese vuelo en el tracker;
 * - `terminar { id }` deja de compartir un vuelo.
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  const ahoraIso = new Date().toISOString();
  const [seguidores, activos] = await Promise.all([leerJson<unknown>("/seguidores"), leerJson<unknown>("/seguimientos/activos")]);
  if (seguidores.status === 401 || activos.status === 401) return error("Tu sesión venció.", 401);
  return NextResponse.json(
    {
      // `null` es que no se pudo leer (invariante 2), no "no tenés".
      seguidores: seguidores.datos ? seguidoresDeRespuesta(seguidores.datos, TRACKER_URL).map(seguidorApp) : null,
      compartidos: activos.datos
        ? activosDeRespuesta(activos.datos).map((s) => compartidoApp(s, urlDeSeguimiento(SITIO_URL, s.token, TRACKER_URL), ahoraIso))
        : null,
      textoInvitacion: TEXTO_DE_INVITACION,
    },
    SIN_CACHE,
  );
}

type Pedido = { accion?: string; id?: string; apodo?: string; seguimientoId?: string; seguidorIds?: unknown };

export async function POST(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  const p = ((await req.json().catch(() => null)) ?? {}) as Pedido;
  const id = String(p.id ?? "");
  switch (p.accion) {
    case "invitar": {
      const r = await invitarSeguidor(String(p.apodo ?? ""));
      return "error" in r ? error(r.error, 422) : NextResponse.json({ seguidor: seguidorApp(r.seguidor) });
    }
    case "renombrar": {
      const r = await renombrarSeguidor(id, String(p.apodo ?? ""));
      return "error" in r ? error(r.error, 422) : NextResponse.json({ ok: true });
    }
    case "quitar": {
      const r = await quitarSeguidor(id);
      return "error" in r ? error(r.error, 422) : NextResponse.json({ ok: true });
    }
    case "asignar": {
      const ids = Array.isArray(p.seguidorIds) ? p.seguidorIds.filter((x): x is string => typeof x === "string") : [];
      const r = await asignarSeguidores(String(p.seguimientoId ?? ""), ids);
      return "error" in r ? error(r.error, 422) : NextResponse.json({ seguidorIds: r.seguidorIds });
    }
    case "terminar": {
      const r = await terminarSeguimiento(id);
      return "error" in r ? error(r.error, 422) : NextResponse.json({ ok: true });
    }
    default:
      return error("Acción desconocida", 400);
  }
}
