import { NextRequest, NextResponse } from "next/server";
import { getAirport } from "@/lib/airports";
import { armarResumenApp } from "@/lib/resumen-app";
import { anioDeLaUrl, cargarTuAno } from "@/lib/tu-ano-servidor";
import type { Aircraft, Flight, Logbook } from "@/types";

/**
 * El Resumen y Tu año en vuelo ya calculados, para la app de iOS (0.11). Con el token en
 * `Authorization`, como `/api/app/inicio`; `cargarTuAno` usa `apiFetch`, que lee el Bearer antes
 * que la cookie (`getSessionToken`). `?anio=` elige el año de Tu año (por defecto, el actual en
 * hora argentina).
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
  const resumen = armarResumenApp({
    bitacora: (d.flights || []) as Flight[],
    aircraft: (d.aircraft || []) as Aircraft[],
    logbooks,
    todayIso: new Date().toISOString().slice(0, 10),
    ubicar: (icao) => {
      const a = getAirport(icao);
      return a ? { name: a.name, label: a.label, lat: a.lat, lon: a.lon, city: a.city } : null;
    },
  });

  const tu = await cargarTuAno(anioDeLaUrl(req.nextUrl.searchParams.get("anio") ?? undefined));
  const tuAno = tu.estado === "ok" ? { datos: tu.datos, anios: tu.anios, anioActual: tu.anioActual } : null;

  return NextResponse.json({ ...resumen, tuAno }, { headers: { "Cache-Control": "no-store" } });
}
