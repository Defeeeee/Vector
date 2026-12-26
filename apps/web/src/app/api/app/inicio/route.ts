import { NextRequest, NextResponse } from "next/server";
import { armarInicio } from "@/lib/inicio";
import { leerDatosDelInicio } from "@/lib/inicio-servidor";
import { soloVolados } from "@/lib/simulador";

/**
 * El inicio ya calculado, para la app de iOS (3.63.0). La app manda su token en `Authorization`
 * (no tiene la cookie de la web) y esta ruta pide lo mismo que la página del inicio, con la misma
 * cuenta (`armarInicio`): "¿puedo volar hoy?" sale de un solo lugar, el de la web, citando la RAAC.
 *
 * Un 401 del backend vuelve como 401: la app renueva el token y reintenta.
 */
export const dynamic = "force-dynamic";

export async function GET(req: NextRequest) {
  const auth = req.headers.get("authorization");
  if (!auth?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const r = await leerDatosDelInicio(auth);
  if ("error" in r) return NextResponse.json({ error: r.error }, { status: r.status });
  const inicio = armarInicio(r.datos, new Date());
  // La lista entera de vuelos no viaja: la app pide `/flights` al backend cuando abre la bitácora.
  const { flights, ...resto } = inicio;
  return NextResponse.json({
    ...resto,
    vuelosVolados: soloVolados(flights, r.datos.aircraft).length,
    servidoEn: new Date().toISOString(),
  });
}
