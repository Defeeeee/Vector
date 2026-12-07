import { NextRequest, NextResponse } from "next/server";
import { asegurarPlan, guardarPlan } from "@/actions/plan-de-vuelo";
import { getAirport } from "@/lib/airports";
import { leerFormulario } from "@/lib/formulario-plan";
import { oficinasAro } from "@/lib/oficinas-aro-disco";
import { armarPlanApp } from "@/lib/plan-app";
import { completarFormularioApp, oficinasParaElegir } from "@/lib/plan-app-editor";
import { esUuid } from "@/lib/plan-nuevo";
import { leerPlan, leerRespuestas } from "@/lib/plan-de-vuelo-servidor";

/**
 * Un plan de vuelo para la app de iOS (0.10). `GET` lo devuelve revisado (`lib/plan-app.ts`) con el
 * formulario crudo para el editor nativo; `PUT {formulario, nuevo?}` lo guarda por las mismas acciones
 * que el editor de la web (`guardarPlan`, o `asegurarPlan` si es nuevo: idempotente por id, el id lo
 * pone el teléfono) y contesta igual que el `GET`, con la revisión de lo recién guardado.
 */
export const dynamic = "force-dynamic";

const sinToken = (req: NextRequest) => !req.headers.get("authorization")?.startsWith("Bearer ");

async function responder(id: string) {
  const [plan, respuestas] = await Promise.all([leerPlan(id), leerRespuestas(id)]);
  if (!plan) return NextResponse.json({ error: "No se encontró el plan" }, { status: 404 });
  const formulario = leerFormulario(plan.formulario);
  return NextResponse.json(
    { ...armarPlanApp(plan, respuestas, new Date().toISOString()), formulario, oficinas: oficinasParaElegir(formulario, oficinasAro()) },
    { headers: { "Cache-Control": "no-store" } },
  );
}

export async function GET(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  if (sinToken(req)) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  return responder((await params).id);
}

export async function PUT(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  if (sinToken(req)) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const { id } = await params;
  if (!esUuid(id)) return NextResponse.json({ error: "Id inválido" }, { status: 400 });
  const cuerpo = (await req.json().catch(() => null)) as { formulario?: unknown; nuevo?: boolean } | null;
  if (!cuerpo?.formulario) return NextResponse.json({ error: "Falta el formulario" }, { status: 400 });
  const f = completarFormularioApp(leerFormulario(cuerpo.formulario), getAirport, oficinasAro());
  const r = cuerpo.nuevo ? await asegurarPlan(id, f) : await guardarPlan(id, f);
  if ("error" in r) return NextResponse.json({ error: r.error }, { status: 422 });
  return responder(id);
}
