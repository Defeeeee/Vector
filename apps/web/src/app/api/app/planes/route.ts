import { NextRequest, NextResponse } from "next/server";
import { listarPlanes } from "@/lib/plan-de-vuelo-servidor";
import { resumenPlanApp } from "@/lib/plan-app";

/**
 * Los planes de vuelo para la app de iOS (0.10), ya leídos (`lib/plan-app.ts`). La app manda su
 * token en `Authorization` y `getSessionToken` lo usa como la cookie de la web.
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const planes = await listarPlanes();
  if (!planes) return NextResponse.json({ error: "No pudimos leer tus planes" }, { status: 502 });
  return NextResponse.json(planes.map(resumenPlanApp), { headers: { "Cache-Control": "no-store" } });
}
