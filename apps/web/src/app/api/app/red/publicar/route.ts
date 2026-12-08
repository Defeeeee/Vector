import { NextResponse, type NextRequest } from "next/server";
import { apiFetch } from "@/lib/api";
import { prepararPublicaciones } from "@/lib/publicaciones-servidor";
import { publicacionApp } from "@/lib/red-app";
import { error, faltaElToken, sinToken } from "@/lib/red-app-servidor";
import { mensajeDeErrorApi } from "@/lib/social";
import type { Publicacion } from "@/types";

/**
 * Publicar desde la app de iOS: texto y hasta cuatro fotos, como `/api/social/publicaciones` de la web
 * (que es por cookie). El multipart va tal cual al backend, con las fotos en `foto_0`…`foto_3` (un campo
 * repetido lo ignora). La app las achica antes y el backend las vuelve a codificar sin EXIF.
 *
 * La app no adjunta vuelos todavía: de la bitácora no sale nada que el piloto no elija (invariante 14).
 * Si llega un `vuelo_id`, se descarta acá.
 */
export const dynamic = "force-dynamic";

const TIMEOUT_PUBLICAR_MS = 60_000;

export async function POST(req: NextRequest) {
  if (sinToken(req)) return faltaElToken();
  let entrada: FormData;
  try {
    entrada = await req.formData();
  } catch {
    return error("No se pudo leer lo que mandaste. Probá de nuevo.", 400);
  }
  const formulario = new FormData();
  const texto = entrada.get("texto");
  if (typeof texto === "string" && texto.trim()) formulario.append("texto", texto.trim());
  for (let i = 0; i < 4; i++) {
    const f = entrada.get(`foto_${i}`);
    if (f && typeof f !== "string") formulario.append(`foto_${i}`, f, f.name || `foto_${i}.jpg`);
  }

  const res = await apiFetch("/publicaciones", { method: "POST", body: formulario }, { timeoutMs: TIMEOUT_PUBLICAR_MS });
  const cuerpo = await res.json().catch(() => null);
  if (!res.ok) {
    const porDefecto = res.status === 503 ? "No se pudo contactar al servidor. Probá de nuevo en un momento." : "No se pudo publicar.";
    return error(mensajeDeErrorApi(cuerpo, porDefecto), res.status);
  }
  const [p] = prepararPublicaciones([cuerpo as Publicacion]);
  return NextResponse.json(publicacionApp(p), { status: 201 });
}
