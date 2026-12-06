import { NextRequest, NextResponse } from "next/server";
import { armarInicio } from "@/lib/inicio";
import { soloVolados } from "@/lib/simulador";
import type { Logbook } from "@/types";

/**
 * El inicio ya calculado, para la app de iOS (3.63.0). La app manda su token en `Authorization`
 * (no tiene la cookie de la web) y esta ruta pide lo mismo que la página del inicio, con la misma
 * cuenta (`armarInicio`): "¿puedo volar hoy?" sale de un solo lugar, el de la web, citando la RAAC.
 *
 * Un 401 del backend vuelve como 401: la app renueva el token y reintenta.
 */
const API_URL = process.env.API_URL || "http://127.0.0.1:7477/api";

export const dynamic = "force-dynamic";

export async function GET(req: NextRequest) {
  const auth = req.headers.get("authorization");
  if (!auth?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const pedir = (ruta: string) =>
    fetch(`${API_URL}${ruta}`, { headers: { Authorization: auth }, cache: "no-store", signal: AbortSignal.timeout(15000) });

  let dash: Response, libros: Response;
  try {
    [dash, libros] = await Promise.all([pedir("/dashboard"), pedir("/logbooks")]);
  } catch {
    return NextResponse.json({ error: "No pudimos hablar con el servidor" }, { status: 502 });
  }
  if (dash.status === 401) return NextResponse.json({ error: "Sesión vencida" }, { status: 401 });
  if (!dash.ok) return NextResponse.json({ error: "No pudimos leer tu bitácora" }, { status: 502 });

  const d = await dash.json();
  const logbooks: Logbook[] = libros.ok ? await libros.json() : [];
  const inicio = armarInicio(
    {
      bitacora: d.flights || [],
      aircraft: d.aircraft || [],
      profile: d.profile || null,
      packs: d.packs || [],
      documents: d.documents || [],
      logbooks,
      unavailable: d.unavailable || [],
      transactions: d.transactions || [],
      balance: typeof d.balance === "number" ? d.balance : 0,
    },
    new Date()
  );
  // La lista entera de vuelos no viaja: la app pide `/flights` al backend cuando abre la bitácora.
  const { flights, ...resto } = inicio;
  return NextResponse.json({
    ...resto,
    vuelosVolados: soloVolados(flights, d.aircraft || []).length,
    servidoEn: new Date().toISOString(),
  });
}
