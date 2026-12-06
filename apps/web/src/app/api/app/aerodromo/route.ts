import { NextRequest, NextResponse } from "next/server";
import { getAirport } from "@/lib/airports";
import { armarAerodromoApp } from "@/lib/aerodromo-app";
import { climaDe, type Clima } from "@/lib/clima-servidor";
import { fichaConLoDelPiloto } from "@/lib/ficha-servidor";

/**
 * La ficha de un aeródromo ya leída, para la app de iOS (0.8): MADHEL y el AIP, los NOTAM en
 * palabras simples y el METAR y el TAF leídos (`lib/aerodromo-app.ts`), con lo mismo que dibuja la
 * ficha de Aeródromos de la web.
 *
 * - `GET ?icao=` arma con lo que tiene el servidor: la copia mensual de MADHEL y la descarga de los
 *   NOTAM del país, si está al día. `pedirleAAnac` le dice a la app qué le falta.
 * - `POST {icao, madhel, notams}` con lo que el teléfono le preguntó a ANAC (el servidor nunca le
 *   pregunta: está bloqueado), igual que el `POST` de `/api/notams` desde el navegador.
 *
 * Sin token: es lo mismo que la ficha pública de `/api/notams` y `/api/weather`.
 */
export const dynamic = "force-dynamic";

async function responder(icao: string, madhel: unknown, notams: unknown) {
  const ap = getAirport(icao);
  if (!ap) return NextResponse.json({ error: "No conocemos ese aeródromo" }, { status: 404 });
  const ficha = fichaConLoDelPiloto(ap.icao, madhel, notams);
  let clima: Clima | null = null;
  try {
    clima = await climaDe(ap.icao);
  } catch {
    clima = null; // sin METAR la ficha sale igual, y la app dice que no se pudo leer
  }
  return NextResponse.json(
    {
      ...armarAerodromoApp(ap, ficha, clima, new Date()),
      indicador: ficha.indicator,
      pedirleAAnac: { madhel: ficha.madhel === null, notams: ficha.notams === null },
    },
    { headers: { "Cache-Control": "no-store" } },
  );
}

const codigo = (v: unknown) => (typeof v === "string" ? v.trim().toUpperCase() : "");

export async function GET(req: NextRequest) {
  const icao = codigo(req.nextUrl.searchParams.get("icao"));
  if (icao.length < 3) return NextResponse.json({ error: "Falta el aeródromo" }, { status: 400 });
  return responder(icao, null, null);
}

export async function POST(req: NextRequest) {
  let cuerpo: { icao?: unknown; madhel?: unknown; notams?: unknown };
  try {
    cuerpo = await req.json();
  } catch {
    return NextResponse.json({ error: "Cuerpo inválido" }, { status: 400 });
  }
  const icao = codigo(cuerpo.icao);
  if (icao.length < 3) return NextResponse.json({ error: "Falta el aeródromo" }, { status: 400 });
  return responder(icao, cuerpo.madhel ?? null, cuerpo.notams ?? null);
}
