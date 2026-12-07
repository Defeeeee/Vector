import { NextRequest, NextResponse } from "next/server";
import { cancelarPlan, enviarDemora, enviarPlan } from "@/actions/plan-de-vuelo";
import { apiFetch } from "@/lib/api";

/**
 * Lo que la app de iOS (0.10) hace con un plan, por las **mismas funciones del servidor** que la web
 * (`actions/plan-de-vuelo.ts`): mandarlo a la oficina, la demora (DLA), la cancelación (CNL) y
 * "No lo volé". Todo se rearma en el servidor con lo guardado; la app sólo dice qué y, en la demora,
 * la hora nueva en UTC.
 *
 * `{ accion: "mandar" | "demora" | "cancelar" | "no-lo-vole", hora? }`
 */
export const dynamic = "force-dynamic";

export async function POST(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const { id } = await params;
  const cuerpo = (await req.json().catch(() => ({}))) as { accion?: string; hora?: string };
  let r: { error: string } | { ok: true } | Record<string, unknown>;
  switch (cuerpo.accion) {
    case "mandar":
      r = await enviarPlan(id, "aro");
      break;
    case "demora":
      r = await enviarDemora(id, "aro", String(cuerpo.hora ?? ""));
      break;
    case "cancelar":
      r = await cancelarPlan(id, "aro");
      break;
    case "no-lo-vole": {
      const res = await apiFetch(`/planes-de-vuelo/${encodeURIComponent(id)}`, { method: "PATCH", body: JSON.stringify({ descartado: true }) });
      r = res.ok ? { ok: true } : { error: "No se pudo anotar." };
      break;
    }
    default:
      return NextResponse.json({ error: "Acción desconocida" }, { status: 400 });
  }
  if ("error" in r && typeof r.error === "string") return NextResponse.json({ error: r.error }, { status: 422 });
  return NextResponse.json(r);
}
