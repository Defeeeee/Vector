import { NextRequest, NextResponse } from "next/server";
import { getAirport } from "@/lib/airports";
import { aplicarAvion, duplicar, formularioVacio, leerFormulario } from "@/lib/formulario-plan";
import { oficinasAro } from "@/lib/oficinas-aro-disco";
import { catalogoServidor } from "@/lib/catalogo-servidor";
import { completarFormularioApp, oficinasParaElegir } from "@/lib/plan-app-editor";
import { formularioDesdeLaApp, leerRutaParaPlan } from "@/lib/plan-desde-ruta";
import { resolverPunto } from "@/lib/resolucion-puntos";
import { avionesParaPlan, leerPlan, pilotoParaPlan } from "@/lib/plan-de-vuelo-servidor";

/**
 * Con qué arranca el editor nativo (iOS 0.10), armado como en la web: `POST {}` es un plan en blanco
 * con la fecha de hoy en UTC; `{duplicarDe}` copia ese plan sin fecha, hora ni demoras (`duplicar`);
 * `{formulario, aircraftId}` le aplica el perfil del avión del Hangar y el piloto (`aplicarAvion`:
 * matrícula, tipo, equipo, la 18 fija, color, ELT, comandante y teléfono). No guarda nada.
 */
export const dynamic = "force-dynamic";

export async function POST(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const cuerpo = ((await req.json().catch(() => null)) ?? {}) as { formulario?: unknown; aircraftId?: string; duplicarDe?: string; ruta?: unknown };
  let f = cuerpo.formulario ? leerFormulario(cuerpo.formulario) : { ...formularioVacio(), dofUtc: new Date().toISOString().slice(0, 10) };
  if (cuerpo.ruta) {
    const r = leerRutaParaPlan(cuerpo.ruta);
    if (!r) return NextResponse.json({ error: "No se entendió la ruta." }, { status: 400 });
    const [aviones, piloto] = await Promise.all([avionesParaPlan(), pilotoParaPlan()]);
    f = completarFormularioApp(formularioDesdeLaApp(r, aviones.find((a) => a.id === cuerpo.aircraftId) ?? null, piloto, (codigo, antes, despues) => resolverPunto(codigo, { desde: antes, hasta: despues }, catalogoServidor).punto), getAirport, oficinasAro());
    return NextResponse.json({ formulario: f, oficinas: oficinasParaElegir(f, oficinasAro()) }, { headers: { "Cache-Control": "no-store" } });
  }
  if (cuerpo.duplicarDe) {
    const p = await leerPlan(cuerpo.duplicarDe);
    if (!p) return NextResponse.json({ error: "No se encontró el plan para duplicar." }, { status: 404 });
    f = duplicar(leerFormulario(p.formulario));
    if (!f.dofUtc) f.dofUtc = new Date().toISOString().slice(0, 10);
  }
  const avionId = cuerpo.aircraftId ?? (cuerpo.formulario || cuerpo.duplicarDe ? null : undefined);
  if (avionId) {
    const [aviones, piloto] = await Promise.all([avionesParaPlan(), pilotoParaPlan()]);
    const a = aviones.find((x) => x.id === avionId);
    if (!a) return NextResponse.json({ error: "No está ese avión en tu Hangar." }, { status: 404 });
    f = aplicarAvion(f, a, piloto);
  } else if (!cuerpo.formulario && !cuerpo.duplicarDe) {
    // En blanco: el comandante y el teléfono del piloto, como el editor de la web antes de elegir avión.
    const piloto = await pilotoParaPlan();
    f = { ...f, piloto: piloto.comandante || f.piloto };
  }
  f = completarFormularioApp(f, getAirport, oficinasAro());
  return NextResponse.json({ formulario: f, oficinas: oficinasParaElegir(f, oficinasAro()) }, { headers: { "Cache-Control": "no-store" } });
}
