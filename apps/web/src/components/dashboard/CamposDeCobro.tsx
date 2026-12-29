"use client";

import { cobroDelVuelo, importeEnCampo, leerPesos, pesos } from "@/lib/costos";

/**
 * La tarifa por hora y las tasas de un vuelo, con lo que se va a cobrar (migración 063).
 *
 * La usan los dos formularios de Registrar vuelo y la edición de la Bitácora, sólo en modo
 * saldo: con packs el vuelo consume horas y no pesos. Vacía, la tarifa es la del avión.
 *
 * Los campos son de texto y no `type="number"`: ahí "185.000" se guardaría como 185.
 */

const ESTILOS = {
  formulario: {
    grilla: "grid grid-cols-1 sm:grid-cols-2 gap-x-6 gap-y-6 max-lg:grid-cols-2 max-lg:gap-2",
    etiqueta: "font-mono text-[10px] font-semibold text-zinc-400 dark:text-zinc-500 uppercase tracking-wide block max-lg:font-sans max-lg:normal-case max-lg:tracking-normal max-lg:text-[11px] max-lg:font-bold max-lg:text-zinc-500",
    campo:
      "w-full bg-transparent border-b-2 border-zinc-200 dark:border-white/10 focus:border-zinc-900 dark:focus:border-white py-2 text-sm font-semibold text-zinc-900 dark:text-white outline-none transition-colors placeholder:text-zinc-400 dark:placeholder:text-zinc-600",
  },
  tarjeta: {
    grilla: "grid grid-cols-1 md:grid-cols-2 gap-x-12 gap-y-6",
    etiqueta: "text-xs font-medium text-zinc-500 dark:text-zinc-400 block",
    campo:
      "w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none font-bold focus:border-zinc-900 dark:focus:border-white transition-colors placeholder:text-zinc-400 dark:placeholder:text-zinc-600",
  },
  alumno: {
    grilla: "grid grid-cols-2 gap-4 max-lg:gap-2",
    etiqueta: "text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1 block",
    campo:
      "w-full bg-transparent border border-zinc-200 dark:border-white/10 rounded-2xl py-3.5 px-4 outline-none focus:border-zinc-900 dark:focus:border-white/50 text-zinc-900 dark:text-white font-semibold placeholder:text-zinc-400 dark:placeholder:text-zinc-600",
  },
} as const;

export default function CamposDeCobro({
  variante,
  tarifa,
  tasas,
  alCambiarTarifa,
  alCambiarTasas,
  horas,
  costoDelAvion,
  descuento,
  simulador = false,
  cobrado = null,
  claseCampo = "",
}: {
  variante: keyof typeof ESTILOS;
  tarifa: string;
  tasas: string;
  alCambiarTarifa: (v: string) => void;
  alCambiarTasas: (v: string) => void;
  horas: number;
  /** Sin avión elegido, `undefined`; un avión sin precio cargado, 0. */
  costoDelAvion?: number;
  descuento?: { tipo?: string | null; monto?: number | null };
  /** Una sesión de simulador va con cero horas de vuelo: una tarifa por hora no cobraría nada. */
  simulador?: boolean;
  /** Al editar, lo que figura cobrado hoy. */
  cobrado?: number | null;
  claseCampo?: string;
}) {
  const e = ESTILOS[variante];
  const t = simulador ? null : leerPesos(tarifa);
  const s = leerPesos(tasas);
  const seEntiende = t !== undefined && s !== undefined;
  const total = seEntiende ? cobroDelVuelo({ horas, tarifa: t, tasas: s, descuento }, costoDelAvion) : 0;
  // Sin avión ni tarifa propia, el total sería sólo las tasas: mejor no decir ninguno.
  const faltaElAvion = costoDelAvion === undefined && t === null;
  const cambia = cobrado !== null && Math.round(cobrado) !== Math.round(total);

  return (
    <div className="space-y-3 max-lg:space-y-2">
      <div className={e.grilla}>
        {!simulador && (
          <label className={`block space-y-1.5 ${claseCampo}`}>
            <span className={e.etiqueta}>Tarifa por hora ($)</span>
            <input
              type="text"
              inputMode="decimal"
              autoComplete="off"
              name="tarifa_hora"
              value={tarifa}
              onChange={(ev) => alCambiarTarifa(ev.target.value)}
              placeholder={costoDelAvion ? `${importeEnCampo(costoDelAvion)} (avión)` : costoDelAvion === undefined ? "La del avión" : "El avión no tiene"}
              className={e.campo}
            />
          </label>
        )}
        <label className={`block space-y-1.5 ${claseCampo}`}>
          <span className={e.etiqueta}>Tasas ($)</span>
          <input
            type="text"
            inputMode="decimal"
            autoComplete="off"
            name="tasas"
            value={tasas}
            onChange={(ev) => alCambiarTasas(ev.target.value)}
            placeholder="0"
            className={e.campo}
          />
        </label>
      </div>
      <p className="text-xs text-zinc-500 dark:text-zinc-400" aria-live="polite">
        {!seEntiende ? (
          "Escribí el importe en pesos, por ejemplo 185.000."
        ) : total > 0 && !faltaElAvion ? (
          <>
            Se descuentan <span className="data font-bold text-zinc-900 dark:text-white">{pesos(total)}</span> de tu saldo
            {cambia && <> (hoy figura {pesos(cobrado!)})</>}.
          </>
        ) : (
          "Valen sólo para este vuelo: el precio del avión no cambia."
        )}
      </p>
    </div>
  );
}
