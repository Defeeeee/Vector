"use client";

import { useState, useTransition } from "react";
import { ArrowRight, FileText, Loader2 } from "lucide-react";
import { crearPlan } from "@/actions/plan-de-vuelo";
import { formularioDesdePlanificador, type RutaPlanificada } from "@/lib/plan-desde-ruta";

/**
 * El puente del planificador al plan de vuelo: crea un plan guardado con lo que el
 * planificador ya sabe y abre el editor.
 *
 * - **Se llena:** salida, destino, la ruta en formato OACI, la velocidad (si la TAS es la
 *   del avión y no la estimada) y el nivel (si hay altitud cargada), más el perfil del avión.
 * - **Se sugiere, no se llena** (Federico, 2026-10-19): la duración, con el viento que usó
 *   el planificador, y la autonomía con el combustible a bordo. Aparecen arriba de su campo
 *   y se aplican con un toque.
 */

export default function ArmarDesdePlanificador(props: RutaPlanificada) {
  const [pendiente, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);

  return (
    <section
      data-imprimir="no"
      className="rounded-3xl border border-zinc-200 dark:border-white/10 bg-white dark:bg-carbon p-5 md:p-6 flex flex-col sm:flex-row sm:items-center gap-4"
    >
      <span className="w-11 h-11 rounded-2xl bg-zinc-900 dark:bg-white flex items-center justify-center shrink-0">
        <FileText className="w-5 h-5 text-white dark:text-zinc-900" />
      </span>
      <span className="flex-1 min-w-0">
        <span className="block text-sm font-bold text-zinc-900 dark:text-white">Plan de vuelo para EANA</span>
        <span className="block text-xs text-zinc-500 dark:text-zinc-400 leading-relaxed">
          Con esta ruta y {props.aeronave ? props.aeronave.registration : "el avión que elijas"}: te sugiere la duración y la
          autonomía, y queda guardado en Plan de vuelo.
        </span>
        {error && <span className="block mt-1 text-xs text-red-600">{error}</span>}
      </span>
      <button
        type="button"
        disabled={pendiente}
        onClick={() =>
          startTransition(async () => {
            setError(null);
            const r = await crearPlan(formularioDesdePlanificador(props));
            if (r && "error" in r) setError(r.error);
          })
        }
        className="bg-aviation-cyan text-noche hover:bg-sky-300 inline-flex items-center justify-center gap-2 px-5 py-3 rounded-full text-sm font-semibold disabled:opacity-60 shrink-0"
      >
        {pendiente ? <Loader2 className="w-4 h-4 animate-spin" /> : <ArrowRight className="w-4 h-4" />}
        Armar plan de vuelo
      </button>
    </section>
  );
}
