import { NextResponse, type NextRequest } from "next/server";
import { listarComentarios } from "@/actions/social";
import { comentarioApp } from "@/lib/red-app";
import { error, faltaElToken, SIN_CACHE, sinToken } from "@/lib/red-app-servidor";

/**
 * Los comentarios de una publicación para la app de iOS, por la misma función que la web
 * (`listarComentarios`): el backend calcula con la sesión cuáles puede borrar quien mira, y la fecha
 * baja escrita.
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  if (sinToken(req)) return faltaElToken();
  const r = await listarComentarios((await params).id);
  if (!r.ok) return error(r.error, 502);
  return NextResponse.json({ comentarios: r.comentarios.map(comentarioApp) }, SIN_CACHE);
}
