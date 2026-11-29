import Link from "next/link";
import { redirect } from "next/navigation";
import { ChevronLeft } from "lucide-react";
import { apiFetch } from "@/lib/api";
import PageHeader from "@/components/dashboard/PageHeader";
import PesoBalanceoClient from "@/components/dashboard/tools/PesoBalanceoClient";
import type { Aircraft } from "@/types";

export const metadata = { title: "Peso y balanceo | Vector" };

/**
 * Peso y balanceo (3.57.0): cuelga de Herramientas y se llega también desde la ruta del Mapa, con el
 * avión y lo que quema el vuelo en la URL (`?avion=` y `?quemado=` en litros). Los aviones se piden sin
 * cache: los datos del manual se guardan desde esta misma pantalla.
 */
export default async function PesoBalanceoPage({ searchParams }: { searchParams: Promise<{ avion?: string; quemado?: string }> }) {
  const q = await searchParams;
  const res = await apiFetch("/aircraft", { cache: "no-store" });
  if (res.status === 401) redirect("/api/auth/logout?redirect=/login?expirada=1");
  const aviones: Aircraft[] = res.ok ? ((await res.json().catch(() => [])) as Aircraft[]).filter((a) => !a.is_simulator) : [];
  const quemado = Number(q.quemado);
  return (
    <div className="space-y-8 md:space-y-10 animate-in fade-in slide-in-from-bottom-4 duration-700 pb-20">
      <div className="space-y-4">
        <Link href="/dashboard/tools" className="inline-flex items-center gap-1 min-h-11 text-sm font-semibold text-zinc-500 dark:text-zinc-400 hover:text-zinc-900 dark:hover:text-white">
          <ChevronLeft className="w-4 h-4" aria-hidden="true" /> Herramientas
        </Link>
        <PageHeader eyebrow="Con los datos del manual de tu avión" title="Peso y balanceo" />
      </div>
      <PesoBalanceoClient
        aviones={aviones.map((a) => ({ id: a.id, registration: a.registration, type: a.type, fuel_capacity_l: a.fuel_capacity_l ?? null, peso_balanceo: a.peso_balanceo ?? null }))}
        avionInicial={typeof q.avion === "string" ? q.avion : null}
        quemadoInicial={Number.isFinite(quemado) && quemado > 0 ? Math.round(quemado) : null}
      />
    </div>
  );
}
