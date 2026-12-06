import fs from "node:fs/promises";
import path from "node:path";
import { NextRequest, NextResponse } from "next/server";
import { getSessionToken } from "@/actions/auth";
import { carpetaDeDatos } from "@/lib/madhel-descargado";
import { traficoCerca, type FotoTrafico } from "@/lib/trafico";

/**
 * El tráfico cercano para la pantalla de vuelo (3.58.0): la foto que deja el grabador ADS-B en
 * `~/Vector/datos/trafico-adsb.json` cada 10 s, filtrada alrededor de `lat`/`lon`. No le pide nada a
 * adsb.fi: eso ya lo hace el grabador. Pide sesión (es para quien vuela con Vector) y no guarda la
 * posición que llega. La app de iOS manda su token en `Authorization` (no tiene la cookie).
 */
export const dynamic = "force-dynamic";

let memo: { mtimeMs: number; foto: FotoTrafico } | null = null;

async function leerFoto(): Promise<FotoTrafico | null> {
  const archivo = path.join(carpetaDeDatos(), "trafico-adsb.json");
  try {
    const st = await fs.stat(archivo);
    if (memo && memo.mtimeMs === st.mtimeMs) return memo.foto;
    const foto = JSON.parse(await fs.readFile(archivo, "utf8")) as FotoTrafico;
    memo = { mtimeMs: st.mtimeMs, foto };
    return foto;
  } catch {
    return null;
  }
}

export async function GET(req: NextRequest) {
  const conToken = req.headers.get("authorization")?.startsWith("Bearer ") ?? false;
  if (!conToken && !(await getSessionToken())) return NextResponse.json({ error: "Tu sesión venció." }, { status: 401 });
  const p = req.nextUrl.searchParams;
  const lat = Number(p.get("lat")), lon = Number(p.get("lon"));
  if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) {
    return NextResponse.json({ error: "Falta la posición." }, { status: 400 });
  }
  const excluir = (p.get("excluir") ?? "").slice(0, 16) || null;
  return NextResponse.json(traficoCerca(await leerFoto(), lat, lon, Date.now(), excluir), { headers: { "Cache-Control": "no-store" } });
}
