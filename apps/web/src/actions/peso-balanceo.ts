"use server";

import { revalidatePath } from "next/cache";
import { apiFetch } from "@/lib/api";
import { esErrorDeRedirect } from "@/lib/redirect-error";
import { leerPerfil, type PerfilPesoBalanceo } from "@/lib/peso-balanceo";

const ID_AVION_RE = /^[\w-]{1,64}$/;

/** Guarda el peso y balanceo del manual en el avión (`aircraft.peso_balanceo`, migración 060). */
export async function guardarPesoBalanceo(aircraftId: string, perfil: PerfilPesoBalanceo): Promise<{ error: string } | { ok: true }> {
  if (!ID_AVION_RE.test(aircraftId)) return { error: "Ese avión no existe." };
  const limpio = leerPerfil(perfil);
  if (!limpio) return { error: "Faltan datos del avión." };
  try {
    const res = await apiFetch(`/aircraft/${aircraftId}`, { method: "PATCH", body: JSON.stringify({ peso_balanceo: limpio }) });
    if (!res.ok) return { error: "No se pudo guardar el peso y balanceo del avión." };
    revalidatePath("/dashboard/tools/peso-balanceo");
    revalidatePath("/dashboard/settings");
    revalidatePath("/dashboard/mapa");
    return { ok: true };
  } catch (e) {
    if (esErrorDeRedirect(e)) throw e;
    return { error: "Error de conexión con el servidor." };
  }
}
