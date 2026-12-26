import type { DatosDelInicio } from "@/lib/inicio";
import type { Logbook } from "@/types";

/**
 * Lo que el inicio lee del backend, con el token de la app en `Authorization`. Lo usan
 * `/api/app/inicio` y `/api/app/preparar` (que contesta "¿puedo volar?" a la fecha del vuelo con la
 * misma cuenta, `armarInicio`).
 */
const API_URL = process.env.API_URL || "http://127.0.0.1:7477/api";

export type LecturaInicio = { datos: DatosDelInicio } | { error: string; status: 401 | 502 };

export async function leerDatosDelInicio(auth: string): Promise<LecturaInicio> {
  const pedir = (ruta: string) =>
    fetch(`${API_URL}${ruta}`, { headers: { Authorization: auth }, cache: "no-store", signal: AbortSignal.timeout(15000) });
  let dash: Response, libros: Response;
  try {
    [dash, libros] = await Promise.all([pedir("/dashboard"), pedir("/logbooks")]);
  } catch {
    return { error: "No pudimos hablar con el servidor", status: 502 };
  }
  if (dash.status === 401) return { error: "Sesión vencida", status: 401 };
  if (!dash.ok) return { error: "No pudimos leer tu bitácora", status: 502 };
  const d = await dash.json();
  const logbooks: Logbook[] = libros.ok ? await libros.json() : [];
  return {
    datos: {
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
  };
}
