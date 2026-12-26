import { NextRequest, NextResponse } from "next/server";
import { apiFetch } from "@/lib/api";
import { leerPedido } from "@/lib/revision";
import { tokenValido } from "@/lib/seguimiento";

/**
 * Comentar o marcar como vista una navegación, desde la página pública `/revisar/[token]` (migración 062). Sin
 * sesión (`anonimo`): lo hace quien tenga el link. Se reenvía sólo lo que `leerPedido` reconoce, y el backend lo
 * vuelve a validar. Contesta la revisión entera, ya con lo nuevo.
 */
const sinCache = { "Cache-Control": "no-store" };

export async function POST(req: NextRequest, { params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  if (!tokenValido(token)) return NextResponse.json({ detail: "Esa revisión no existe o ya venció." }, { status: 404 });
  const pedido = leerPedido(await req.json().catch(() => null));
  if (!pedido) return NextResponse.json({ detail: "Falta tu nombre o el comentario." }, { status: 400 });
  const res = await apiFetch(
    `/publico/revisiones/${token}/${pedido.accion === "visto" ? "visto" : "comentarios"}`,
    { method: "POST", body: JSON.stringify(pedido.cuerpo), cache: "no-store" },
    { anonimo: true }
  ).catch(() => null);
  if (!res) return NextResponse.json({ detail: "Sin conexión con el servidor." }, { status: 502 });
  const datos = await res.json().catch(() => null);
  if (!res.ok || !datos) return NextResponse.json({ detail: typeof datos?.detail === "string" ? datos.detail : "No se pudo." }, { status: res.ok ? 502 : res.status, headers: sinCache });
  return NextResponse.json(datos, { headers: sinCache });
}
