import { NextResponse } from "next/server";
import { armarMapa } from "@/lib/mapa-datos";
import { armarDatosVuelo } from "@/lib/datos-vuelo";
import { VERSION } from "@/lib/pwa";

/**
 * GET /api/app/datos-vuelo — los espacios aéreos, las FIR, los corredores VFR y los aeródromos
 * para la pantalla de vuelo de la app de iOS (`lib/datos-vuelo.ts`). Estático y sin sesión: es
 * lo mismo que dibuja el Mapa, y la app lo guarda para volar sin red.
 */
export const dynamic = "force-static";

export function GET() {
  return NextResponse.json(armarDatosVuelo(armarMapa(), VERSION), { headers: { "Cache-Control": "public, max-age=86400" } });
}
