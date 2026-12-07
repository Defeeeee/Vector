import fs from "node:fs";
import path from "node:path";
import { NextRequest, NextResponse } from "next/server";
import { leerFormulario, revisar } from "@/lib/formulario-plan";
import { planVigente, type Demora } from "@/lib/demora-plan";
import { nombreDelArchivo } from "@/lib/plan-de-vuelo";
import { firmaGuardada, leerPlan } from "@/lib/plan-de-vuelo-servidor";
import { pdfPlanDeVuelo } from "@/lib/plan-de-vuelo-pdf";

/**
 * El PDF del plan (el formulario de EANA, con la firma guardada si hay) para la app de iOS (0.10).
 * Es el mismo armado que el editor de la web hace en el navegador y `enviarPlan` en el servidor.
 * Con errores no se arma, como en la web: la oficina lo rechazaría.
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const { id } = await params;
  const plan = await leerPlan(id);
  if (!plan) return NextResponse.json({ error: "No se encontró el plan" }, { status: 404 });
  const r = revisar(leerFormulario(plan.formulario), new Date().toISOString());
  if (r.errores.length > 0) return NextResponse.json({ error: "Al plan le faltan casillas: completalo antes de bajarlo." }, { status: 422 });
  const firma = await firmaGuardada();
  const firmaPng = firma ? new Uint8Array(Buffer.from(firma.split(",")[1] ?? "", "base64")) : undefined;
  const fondoJpg = new Uint8Array(fs.readFileSync(path.join(process.cwd(), "src", "lib", "plan-de-vuelo-eana.jpg")));
  const vigente = planVigente(r.plan, (plan.demoras ?? []) as Demora[]);
  const pdf = await pdfPlanDeVuelo(vigente, { fondoJpg, firmaPng });
  return new NextResponse(Buffer.from(pdf), {
    headers: {
      "Content-Type": "application/pdf",
      "Content-Disposition": `inline; filename="${nombreDelArchivo(vigente)}"`,
      "Cache-Control": "no-store",
    },
  });
}
