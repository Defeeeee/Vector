import { NextRequest, NextResponse } from "next/server";
import { limpiarFotoDeFirma } from "@/lib/limpiar-firma-servidor";

/**
 * Limpia la foto de una firma para la app de iOS (Fase 5 del plan 12), con el mismo código que
 * `CapturaFirma` usa en el navegador (`lib/limpiar-firma.ts`). No guarda nada: devuelve el PNG
 * limpio y la app lo muestra; se guarda recién con «Guardar» (`/api/app/firmas`, POST).
 *
 * `{ foto: <JPEG o PNG en base64>, modo: "firma" | "dorso", ajuste?, colores?, tinta?, giros? }`
 * → `{ png, ancho, alto }` o 422 `{ error }` si no hay firma en la foto.
 */
export const dynamic = "force-dynamic";
export const runtime = "nodejs";

/** Una foto de 1400 px en JPEG pesa ~0,5 MB; 12 MB en base64 deja de sobra y ataja un archivo cualquiera. */
const TOPE_BASE64 = 12 * 1024 * 1024;

export async function POST(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const p = (await req.json().catch(() => ({}))) as Record<string, unknown>;
  const foto = typeof p.foto === "string" ? p.foto.replace(/^data:[^,]*,/, "") : "";
  if (!foto) return NextResponse.json({ error: "Falta la foto." }, { status: 400 });
  if (foto.length > TOPE_BASE64) return NextResponse.json({ error: "La foto es demasiado grande." }, { status: 413 });
  const r = await limpiarFotoDeFirma(Buffer.from(foto, "base64"), {
    modo: p.modo === "dorso" ? "dorso" : "firma",
    ajuste: typeof p.ajuste === "number" ? p.ajuste : 0,
    colores: typeof p.colores === "boolean" ? p.colores : undefined,
    tinta: p.tinta === "negro" ? "negro" : "azul",
    giros: typeof p.giros === "number" ? Math.round(p.giros) : 0,
  });
  if (!r.ok) return NextResponse.json({ error: r.error }, { status: 422 });
  return NextResponse.json({ png: r.png, ancho: r.ancho, alto: r.alto }, { headers: { "Cache-Control": "no-store" } });
}
