import { NextRequest, NextResponse } from "next/server";
import { apiFetch } from "@/lib/api";
import { esErrorDeRedirect } from "@/lib/redirect-error";
import { firmaGuardada } from "@/lib/plan-de-vuelo-servidor";
import { guardarFirma } from "@/actions/plan-de-vuelo";
import {
  agregarConstancia,
  agregarSello,
  borrarFirmaCertificante,
  editarCertificante,
  guardarFirmaCertificante,
  quitarConstancia,
  quitarSello,
} from "@/actions/firmas";
import { armarFirmas, cargoValido, esPng } from "@/lib/firmas-app";
import type { ConstanciaVuelo, FirmaCertificante, SugerenciaCertificante } from "@/lib/firmas-libro";
import type { Flight, Logbook, Profile } from "@/types";

/**
 * «Firmas del libro» para la app de iOS (Fase 5 del plan 12): lo que lee
 * `/dashboard/history/firmas`, ya armado (`lib/firmas-app.ts`), y lo que se cambia, por las
 * **mismas server actions** (`actions/firmas.ts`, que revalidan la pantalla de la web,
 * invariante 8). El PNG de una firma llega ya limpio de `/api/app/firmas/limpiar`.
 *
 * POST `{ accion, ...datos }`:
 * - `titular` `{ png }`: tu firma (la de los planes de vuelo, `guardarFirma`).
 * - `persona` `{ nombre, licencia, autoridadId, png, autorizado }`: una persona nueva. Como en la
 *   web, sólo con `autorizado: true` (certificar es suyo).
 * - `persona-editar` `{ id, nombre?, licencia?, autoridadId?, automatica?, png? }`, `persona-borrar` `{ id }`.
 * - `sello` `{ personaId, etiqueta, autoridadId, png }`, `sello-borrar` `{ id }`.
 * - `constancia` `{ vueloId, png }`, `constancia-borrar` `{ id }`.
 *
 * **Vector nunca dibuja un sello a partir de datos**: todo PNG es una foto o un trazo del piloto.
 */
export const dynamic = "force-dynamic";

const FRESCO = { cache: "no-store" } as const;

async function lista<T>(res: Response): Promise<T[]> {
  if (!res.ok) return [];
  const j = await res.json().catch(() => []);
  return Array.isArray(j) ? (j as T[]) : [];
}

export async function GET(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const [perfilRes, librosRes, vuelosRes, firmasRes, sugerenciasRes, constanciasRes, titular] = await Promise.all([
    apiFetch("/profiles", FRESCO),
    apiFetch("/logbooks", FRESCO),
    apiFetch("/flights", FRESCO),
    apiFetch("/firmas/certificantes", FRESCO),
    apiFetch("/firmas/certificantes/sugerencias", FRESCO),
    apiFetch("/firmas/constancias", FRESCO),
    firmaGuardada(),
  ]);
  if (perfilRes.status === 401 || vuelosRes.status === 401) return NextResponse.json({ error: "Sesión vencida" }, { status: 401 });
  // Sin las personas o los vuelos, la pantalla diría «no hay» cuando no sabe (invariante 2).
  if (!perfilRes.ok || !vuelosRes.ok || !firmasRes.ok || !constanciasRes.ok) {
    return NextResponse.json({ error: "No pudimos leer tus firmas" }, { status: 502 });
  }
  const firmas = armarFirmas({
    perfil: (await lista<Profile>(perfilRes))[0] ?? null,
    vuelos: await lista<Flight>(vuelosRes),
    libros: await lista<Logbook>(librosRes),
    firmas: await lista<FirmaCertificante>(firmasRes),
    sugerencias: await lista<SugerenciaCertificante>(sugerenciasRes),
    constancias: await lista<ConstanciaVuelo>(constanciasRes),
    titular,
  });
  return NextResponse.json(firmas, { headers: { "Cache-Control": "no-store" } });
}

const malo = (error: string) => NextResponse.json({ error }, { status: 400 });
const texto = (v: unknown, max: number) => (typeof v === "string" ? v.trim().slice(0, max) : "");
const ID = /^[0-9a-f-]{36}$/i;
const idDe = (v: unknown) => (typeof v === "string" && ID.test(v) ? v : null);

async function correr(f: () => Promise<{ error: string } | { ok: true } | Record<string, unknown>>): Promise<NextResponse> {
  try {
    const r = await f();
    if ("error" in r && typeof r.error === "string") return NextResponse.json({ error: r.error }, { status: 422 });
    return NextResponse.json(r);
  } catch (e) {
    if (esErrorDeRedirect(e)) throw e;
    return NextResponse.json({ error: "Error de conexión con el servidor." }, { status: 502 });
  }
}

export async function POST(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  const p = (await req.json().catch(() => ({}))) as Record<string, unknown>;

  switch (p.accion) {
    case "titular":
      if (!esPng(p.png)) return malo("Falta tu firma.");
      return correr(() => guardarFirma(p.png as string));

    case "persona":
      if (!esPng(p.png)) return malo("Falta la foto de su firma.");
      if (p.autorizado !== true) return malo("Usá la firma de alguien sólo con su autorización: confirmá que te la dio.");
      return correr(() =>
        guardarFirmaCertificante({ nombre: texto(p.nombre, 120), licencia: texto(p.licencia, 40), autoridadId: cargoValido(p.autoridadId), png: p.png as string })
      );

    case "persona-editar": {
      const id = idDe(p.id);
      if (!id) return malo("Esa persona no existe.");
      const cambios: Parameters<typeof editarCertificante>[1] = {};
      if (typeof p.nombre === "string") {
        if (!p.nombre.trim()) return malo("Falta la aclaración: el nombre de quien certifica.");
        cambios.nombre = texto(p.nombre, 120);
      }
      if (p.licencia !== undefined) cambios.licencia = texto(p.licencia, 40) || null;
      if (p.autoridadId !== undefined) cambios.autoridadId = cargoValido(p.autoridadId);
      if (typeof p.automatica === "boolean") cambios.automatica = p.automatica;
      if (p.png !== undefined) {
        if (!esPng(p.png)) return malo("La firma no es una imagen válida.");
        cambios.png = p.png;
      }
      return correr(() => editarCertificante(id, cambios));
    }
    case "persona-borrar": {
      const id = idDe(p.id);
      if (!id) return malo("Esa persona no existe.");
      return correr(() => borrarFirmaCertificante(id));
    }

    case "sello": {
      const persona = idDe(p.personaId);
      if (!persona) return malo("Esa persona no existe.");
      if (!esPng(p.png)) return malo("Falta la foto del sello.");
      return correr(() => agregarSello(persona, { png: p.png as string, etiqueta: texto(p.etiqueta, 60), autoridadId: cargoValido(p.autoridadId) }));
    }
    case "sello-borrar": {
      const id = idDe(p.id);
      if (!id) return malo("Ese sello no existe.");
      return correr(() => quitarSello(id));
    }

    case "constancia": {
      const vuelo = idDe(p.vueloId);
      if (!vuelo) return malo("Elegí un vuelo.");
      if (!esPng(p.png)) return malo("Falta la foto del sello.");
      return correr(() => agregarConstancia({ vueloId: vuelo, png: p.png as string }));
    }
    case "constancia-borrar": {
      const id = idDe(p.id);
      if (!id) return malo("Esa constancia no existe.");
      return correr(() => quitarConstancia(id));
    }

    default:
      return malo("Acción desconocida");
  }
}
