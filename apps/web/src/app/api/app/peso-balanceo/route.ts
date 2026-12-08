import { NextRequest, NextResponse } from "next/server";
import { calcularPesoBalanceo, faltaEnPerfil, leerPerfil, perfilParaEmpezar } from "@/lib/peso-balanceo";

/**
 * Peso y balanceo para la app de iOS (0.11): la cuenta sale de `lib/peso-balanceo.ts`, no se repite
 * en Swift. POST con el perfil del manual y la carga (peso por estación, litros en la de
 * combustible) y lo que se quema; contesta lo que falta del perfil o el resultado. No lee ni
 * escribe nada: el perfil se guarda en el avión (`PATCH /aircraft/{id}` del backend).
 * GET devuelve el perfil con el que arranca quien todavía no cargó nada.
 */
export const dynamic = "force-dynamic";

const sinToken = (req: NextRequest) => !req.headers.get("authorization")?.startsWith("Bearer ");

export async function GET(req: NextRequest) {
  if (sinToken(req)) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  return NextResponse.json({ perfil: perfilParaEmpezar() });
}

export async function POST(req: NextRequest) {
  if (sinToken(req)) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const cuerpo = (await req.json().catch(() => null)) as { perfil?: unknown; cargas?: Record<string, unknown>; quemadoL?: unknown } | null;
  const perfil = leerPerfil(cuerpo?.perfil);
  if (!perfil) return NextResponse.json({ falta: ["los datos del manual"], resultado: null });
  const falta = faltaEnPerfil(perfil);
  if (falta.length) return NextResponse.json({ falta, resultado: null });
  const cargas: Record<string, number> = {};
  for (const [k, v] of Object.entries(cuerpo?.cargas ?? {})) if (typeof v === "number" && Number.isFinite(v)) cargas[k] = v;
  const quemado = typeof cuerpo?.quemadoL === "number" && Number.isFinite(cuerpo.quemadoL) ? cuerpo.quemadoL : 0;
  return NextResponse.json({ falta: [], resultado: calcularPesoBalanceo(perfil, cargas, quemado) });
}
