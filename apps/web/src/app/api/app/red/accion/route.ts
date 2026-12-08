import { NextResponse, type NextRequest } from "next/server";
import {
  aceptarSolicitud,
  aplaudir,
  borrarComentario,
  borrarPublicacion,
  comentar,
  dejarDeSeguirPiloto,
  desbloquearPiloto,
  rechazarSolicitud,
  seguirPiloto,
} from "@/actions/social";
import { comentarioApp } from "@/lib/red-app";
import { error, faltaElToken, sinToken } from "@/lib/red-app-servidor";

/**
 * Lo que la app de iOS hace en la red, por las **mismas server actions que la web** (`actions/social.ts`):
 * aplaudir, comentar, borrar lo propio, seguir, dejar de seguir, desbloquear y contestar una solicitud.
 * Las de publicaciones no revalidan, como en la web (la excepción al invariante 8); las de seguir sí.
 *
 * `{ accion, id?, handle?, texto? }`
 */
export const dynamic = "force-dynamic";

type Pedido = { accion?: string; id?: string; handle?: string; texto?: string };

export async function POST(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  const p = ((await req.json().catch(() => null)) ?? {}) as Pedido;
  const id = String(p.id ?? "");
  const handle = String(p.handle ?? "");

  switch (p.accion) {
    case "aplaudir":
    case "desaplaudir": {
      const r = await aplaudir(id, p.accion === "aplaudir");
      return r.ok ? NextResponse.json(r.estado) : error(r.error, 422);
    }
    case "comentar": {
      const texto = String(p.texto ?? "").trim();
      if (!texto) return error("Escribí algo para comentar.", 422);
      const r = await comentar(id, texto);
      return r.ok ? NextResponse.json({ comentario: comentarioApp(r.comentario) }) : error(r.error, 422);
    }
    case "borrar-publicacion": {
      const r = await borrarPublicacion(id);
      return r.ok ? NextResponse.json({ ok: true }) : error(r.error, 422);
    }
    case "borrar-comentario": {
      const r = await borrarComentario(id);
      return r.ok ? NextResponse.json({ ok: true }) : error(r.error, 422);
    }
    case "seguir":
    case "dejar-de-seguir":
    case "desbloquear": {
      const r =
        p.accion === "seguir" ? await seguirPiloto(handle) : p.accion === "desbloquear" ? await desbloquearPiloto(handle) : await dejarDeSeguirPiloto(handle);
      return r.ok ? NextResponse.json({ relacion: r.relacion }) : error(r.error, 422);
    }
    case "aceptar-solicitud":
    case "rechazar-solicitud": {
      const r = p.accion === "aceptar-solicitud" ? await aceptarSolicitud(handle) : await rechazarSolicitud(handle);
      return r.ok ? NextResponse.json({ ok: true }) : error(r.error, 422);
    }
    default:
      return error("Acción desconocida", 400);
  }
}
