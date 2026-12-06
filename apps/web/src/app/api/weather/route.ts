import { NextRequest, NextResponse } from "next/server";
import { climaDe } from "@/lib/clima-servidor";

/** El METAR y el TAF de un aeródromo: el cuerpo vive en `lib/clima-servidor.ts`. */

export async function GET(req: NextRequest) {
  const { searchParams } = new URL(req.url);
  const icao = searchParams.get("icao")?.trim().toUpperCase();

  if (!icao || icao.length < 3) {
    return NextResponse.json({ error: "ICAO code is required" }, { status: 400 });
  }

  try {
    return NextResponse.json(await climaDe(icao));
  } catch (err: any) {
    console.error("Error fetching weather in api route:", err);
    return NextResponse.json({ error: err.message || "Failed to fetch weather data" }, { status: 500 });
  }
}
