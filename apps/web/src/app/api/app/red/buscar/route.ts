import { NextResponse, type NextRequest } from "next/server";
import { pilotoApp } from "@/lib/red-app";
import { error, faltaElToken, leerJson, leerResumenApp, SIN_CACHE, sinToken } from "@/lib/red-app-servidor";
import type { PilotoResumen } from "@/types";

/**
 * Buscar pilotos para la app de iOS (`/pilotos?q=` del backend, como `buscarPilotos`): por @ o nombre,
 * desde dos letras, hasta 20. Cada uno con su botón de seguir ya decidido (`botonSeguir`).
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  const q = (req.nextUrl.searchParams.get("q") ?? "").trim();
  if (q.length < 2) return NextResponse.json({ pilotos: [] }, SIN_CACHE);
  const [lista, resumen] = await Promise.all([leerJson<PilotoResumen[]>(`/pilotos?q=${encodeURIComponent(q)}`), leerResumenApp()]);
  if (lista.status === 401) return error("Tu sesión venció.", 401);
  if (!Array.isArray(lista.datos)) return error("No pudimos buscar. Probá de nuevo.", 502);
  const tieneHandle = resumen.ok && !!resumen.resumen.handle;
  return NextResponse.json({ pilotos: lista.datos.slice(0, 20).map((p) => pilotoApp(p, tieneHandle)) }, SIN_CACHE);
}
