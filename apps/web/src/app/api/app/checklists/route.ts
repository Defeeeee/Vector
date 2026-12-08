import { NextRequest, NextResponse } from "next/server";
import { apiFetch } from "@/lib/api";
import { parsearChecklist } from "@/lib/checklist";

/**
 * Las checklists del piloto para la app de iOS (0.11), ya parseadas con `parsearChecklist`: la app
 * no repite el formato. Trae el texto (para editarla), la estructura (para usarla) y los aviones
 * que la tienen asignada. La app guarda la última copia en el teléfono para usarla sin señal.
 */
export const dynamic = "force-dynamic";

interface Breve { id: string; nombre: string; updated_at?: string | null }

export async function GET(req: NextRequest) {
  if (!req.headers.get("authorization")?.startsWith("Bearer ")) return NextResponse.json({ error: "Falta el token" }, { status: 401 });
  try {
    const [lista, aviones] = await Promise.all([apiFetch("/checklists", { cache: "no-store" }), apiFetch("/aircraft", { cache: "no-store" })]);
    if (lista.status === 401 || aviones.status === 401) return NextResponse.json({ error: "Sesión vencida" }, { status: 401 });
    if (!lista.ok) return NextResponse.json({ error: "No pudimos leer tus checklists" }, { status: 502 });
    const breves = (await lista.json()) as Breve[];
    const flota = aviones.ok ? ((await aviones.json().catch(() => [])) as { id: string; checklist_id?: string | null }[]) : [];
    const completas = await Promise.all(
      breves.map(async (b) => {
        const r = await apiFetch(`/checklists/${b.id}`, { cache: "no-store" });
        if (!r.ok) return null;
        const c = (await r.json()) as Breve & { texto: string };
        return {
          id: c.id,
          nombre: c.nombre,
          texto: c.texto,
          actualizada: c.updated_at ?? null,
          estructura: parsearChecklist(c.texto),
          avionIds: flota.filter((a) => a.checklist_id === c.id).map((a) => a.id),
        };
      })
    );
    // Si alguna no se pudo leer, se dice: "no sé" no es "no hay" (invariante 2).
    if (completas.some((c) => c === null)) return NextResponse.json({ error: "No pudimos leer alguna checklist" }, { status: 502 });
    return NextResponse.json({ checklists: completas, servidoEn: new Date().toISOString() }, { headers: { "Cache-Control": "no-store" } });
  } catch {
    return NextResponse.json({ error: "No pudimos hablar con el servidor" }, { status: 502 });
  }
}
