import { NextRequest, NextResponse } from "next/server";
import { parsearChecklist, validarChecklist } from "@/lib/checklist";

/**
 * La vista previa del editor de la app: recibe el texto y devuelve la estructura y, si no entra,
 * el motivo (`validarChecklist`, los mismos topes que el backend). No lee ni escribe nada.
 */
export const dynamic = "force-dynamic";

export async function POST(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const cuerpo = (await req.json().catch(() => null)) as { nombre?: unknown; texto?: unknown } | null;
  if (typeof cuerpo?.texto !== "string") return NextResponse.json({ error: "Falta el texto" }, { status: 400 });
  const nombre = typeof cuerpo.nombre === "string" ? cuerpo.nombre : "";
  return NextResponse.json({ estructura: parsearChecklist(cuerpo.texto), motivo: validarChecklist(nombre, cuerpo.texto) });
}
