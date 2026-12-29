"use client";

import { useEffect, useMemo, useRef, useState, useTransition } from "react";
import { createPortal } from "react-dom";
import { useRouter } from "next/navigation";
import { Loader2, Minus, Plus } from "lucide-react";
import type { Aircraft } from "@/types";
import type { FlightPrefill } from "@/lib/prefill";
import { addAircraft, logFlight } from "@/actions/flight";
import { calculateFlightDuration } from "@/lib/utils";
import { aLocal, aUtc } from "@/lib/horarios";
import CamposDeCobro from "@/components/dashboard/CamposDeCobro";
import { cobroDelFormulario } from "@/lib/costos";
import SugerenciaAdsb from "@/components/dashboard/SugerenciaAdsb";
import { useAvisos } from "@/components/dashboard/Avisos";
import { camposDeFormData, agregar, nuevaClave, sePuedeEncolar, type EntradaCola } from "@/lib/cola-sin-senal";
import { guardarCola, leerColaLocal } from "@/lib/cola-sin-senal-cliente";
import { esErrorDeRed, mensajeDeError } from "@/lib/error-de-red";

/**
 * Registrar un vuelo, versión alumno piloto (Federico, 2026-09-24).
 *
 * El alumno no tiene libro de vuelo, así que no necesita el desglose ANAC, la finalidad
 * ni el libro: fecha, horarios, aterrizajes y avión. El tiempo sale de los horarios con
 * la misma regla que el formulario completo (`calculateFlightDuration`, el cuadro
 * centesimal).
 *
 * Tres elecciones, porque las pide el camino a la PPA (RAAC 61.520(a)):
 * - **Con instructor / Solo**: doble mando (finalidad INST) o vuelo solo (ENT).
 * - **Día / Noche**: la instrucción nocturna y sus aterrizajes.
 * - **Local / Travesía**: en local, un aeródromo o ninguno (queda "LOCAL"); en
 *   travesía, los dos. La ruta no es obligatoria para un local.
 *
 * Los horarios se escriben en hora local y se guardan en UTC, como en el formulario
 * completo (`lib/horarios.ts`).
 *
 * En el teléfono (3.5.1), como el de los pilotos: el avión con chips, "Ahora" en cada hora,
 * los aterrizajes con − y +, y el tiempo con Guardar en una barra fija abajo. Es un `<form>`
 * con el mismo id que el otro (`form-registrar-vuelo`), así el "Guardar" del encabezado de la
 * app (`EncabezadoRegistrar`) también lo envía.
 */

const CODIGO = /^[A-Z0-9]{3,4}$/;
const campo =
  "w-full bg-transparent border border-zinc-200 dark:border-white/10 rounded-2xl py-3.5 px-4 outline-none focus:border-zinc-900 dark:focus:border-white/50 text-zinc-900 dark:text-white font-semibold placeholder:text-zinc-400 dark:placeholder:text-zinc-600";

function Selector<T extends string>({ opciones, valor, alCambiar }: { opciones: [T, string][]; valor: T; alCambiar: (v: T) => void }) {
  return (
    <div className="grid grid-cols-2 gap-1 p-1 rounded-2xl bg-zinc-100 dark:bg-white/5">
      {opciones.map(([v, etiqueta]) => (
        <button
          key={v}
          type="button"
          onClick={() => alCambiar(v)}
          className={`rounded-xl py-2.5 text-sm font-semibold transition-colors ${
            valor === v ? "bg-white dark:bg-zinc-800 text-zinc-900 dark:text-white shadow-sm" : "text-zinc-500 dark:text-zinc-400"
          }`}
        >
          {etiqueta}
        </button>
      ))}
    </div>
  );
}

export default function VueloAlumnoForm({
  aircraft,
  todayIso,
  inicial,
  planVueloId,
  conSaldo = false,
}: {
  aircraft: Aircraft[];
  todayIso: string;
  /** Lo que viene de un plan de vuelo ya volado (`lib/plan-cierre.ts`): avión, ruta y fecha. */
  inicial?: FlightPrefill;
  planVueloId?: string;
  /** Modo saldo: se ofrecen la tarifa y las tasas de este vuelo (migración 063). */
  conSaldo?: boolean;
}) {
  const router = useRouter();
  const { notificar } = useAvisos();
  const [pendiente, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  /** La clave de idempotencia de este alta (migración 058), creada al primer guardado. */
  const claveRef = useRef<string | null>(null);
  const [guardadoEnElTelefono, setGuardadoEnElTelefono] = useState<string | null>(null);

  const aviones = useMemo(() => aircraft.filter((a) => !a.is_simulator), [aircraft]);
  const [origenInicial, destinoInicial] = (inicial?.route ?? "").split(" ");
  const [fecha, setFecha] = useState(inicial?.date ?? todayIso);
  const [salida, setSalida] = useState("");
  const [llegada, setLlegada] = useState("");
  const [aterrizajes, setAterrizajes] = useState("1");
  const [avionId, setAvionId] = useState(
    (inicial?.aircraft_id && aviones.some((a) => a.id === inicial.aircraft_id) ? inicial.aircraft_id : null) ?? aviones[0]?.id ?? ""
  );
  const [conInstructor, setConInstructor] = useState<"si" | "no">("si");
  const [momento, setMomento] = useState<"dia" | "noche">("dia");
  const [tipo, setTipo] = useState<"local" | "travesia">(origenInicial && destinoInicial && origenInicial !== destinoInicial ? "travesia" : "local");
  const [desde, setDesde] = useState(origenInicial ?? "");
  const [hasta, setHasta] = useState(origenInicial !== destinoInicial ? (destinoInicial ?? "") : "");

  const [tarifa, setTarifa] = useState("");
  const [tasas, setTasas] = useState("");

  // Alta rápida de un avión, sin ir al Hangar.
  const [agregando, setAgregando] = useState(aviones.length === 0);
  const [matricula, setMatricula] = useState("");
  const [modelo, setModelo] = useState("");
  const [matriculaNueva, setMatriculaNueva] = useState<string | null>(null);
  useEffect(() => {
    if (!matriculaNueva) return;
    const nuevo = aviones.find((a) => a.registration?.toUpperCase() === matriculaNueva);
    if (nuevo) {
      setAvionId(nuevo.id);
      setMatriculaNueva(null);
    }
  }, [aviones, matriculaNueva]);

  const horas = salida && llegada ? calculateFlightDuration(salida, llegada) : 0;

  // La barra de abajo va en un portal: la página entra con `transform` (ver FlightLogForm).
  const [montado, setMontado] = useState(false);
  useEffect(() => setMontado(true), []);
  // En el teléfono se guarda desde la barra de abajo: el error tiene que quedar a la vista.
  const errorRef = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) errorRef.current?.scrollIntoView({ behavior: "smooth", block: "center" });
  }, [error]);
  // "Ahora": la hora del teléfono, en hora local como el resto del formulario. Se calcula al
  // tocar, no al dibujar (invariante 1).
  const ahora = () => aLocal(new Date().toISOString().slice(11, 16));

  function agregarAvion() {
    setError(null);
    const m = matricula.trim().toUpperCase();
    const t = modelo.trim();
    if (!m || !t) {
      setError("Completá la matrícula y el modelo del avión.");
      return;
    }
    startTransition(async () => {
      const fd = new FormData();
      fd.set("registration", m);
      fd.set("type", t);
      fd.set("icao", t.toUpperCase().replace(/\s+/g, "").slice(0, 4));
      try {
        await addAircraft(fd);
        setMatriculaNueva(m);
        setAgregando(false);
        setMatricula("");
        setModelo("");
        router.refresh();
      } catch (e) {
        setError(mensajeDeError(e, "No se pudo agregar el avión.", typeof navigator !== "undefined" ? navigator.onLine : undefined));
      }
    });
  }

  function guardar() {
    setError(null);
    if (!avionId) return setError("Elegí el avión.");
    if (horas <= 0) return setError("Completá la hora de salida y la de llegada.");
    const origen = desde.trim().toUpperCase();
    const destino = hasta.trim().toUpperCase();
    if (tipo === "travesia" && (!CODIGO.test(origen) || !CODIGO.test(destino))) {
      return setError("En una travesía poné los dos aeródromos, con su código (ej. SADF y SAZS).");
    }
    if (tipo === "local" && origen && !CODIGO.test(origen)) {
      return setError("El aeródromo va con su código, por ejemplo SADF. También podés dejarlo vacío.");
    }
    const importes = new FormData();
    if (conSaldo) {
      importes.set("tarifa_hora", tarifa);
      importes.set("tasas", tasas);
    }
    const cobro = cobroDelFormulario(importes);
    if ("error" in cobro) return setError(cobro.error);
    const ruta = tipo === "travesia" ? `${origen} ${destino}` : origen ? `${origen} ${origen}` : "LOCAL";
    const columna = `pic_${momento === "dia" ? "day" : "night"}_${tipo === "travesia" ? "tra" : "loc"}`;

    startTransition(async () => {
      const fd = new FormData();
      fd.set("aircraft_id", avionId);
      fd.set("date", fecha);
      fd.set("takeoff", aUtc(salida));
      fd.set("landing", aUtc(llegada));
      fd.set("duration", horas.toFixed(1));
      fd.set("landings", String(Math.max(0, parseInt(aterrizajes, 10) || 0)));
      fd.set("route", ruta);
      fd.set("purpose", conInstructor === "si" ? "INST" : "ENT");
      fd.set(columna, horas.toFixed(1));
      importes.forEach((valor, nombre) => fd.set(nombre, valor));
      if (planVueloId) fd.set("plan_vuelo_id", planVueloId);
      // Sin señal el pedido espera en el teléfono y se reintenta con esta clave (migración 058).
      claveRef.current ??= nuevaClave();
      fd.set("clave_cliente", claveRef.current);
      const guardarEnElTelefono = () => {
        const resumen = [ruta === "LOCAL" ? "Local" : ruta.replace(" ", " → "), `${horas.toFixed(1)} h`, conInstructor === "si" ? "con instructor" : "solo"].join(" · ");
        const entrada: EntradaCola = { id: claveRef.current!, tipo: "vuelo", creado: new Date().toISOString(), campos: camposDeFormData(fd), resumen, fallas: 0 };
        if (!guardarCola(agregar(leerColaLocal(), entrada))) {
          setError("Sin señal, y el teléfono no deja guardar el vuelo para después. Probá de nuevo cuando tengas señal, sin cerrar la app.");
          return;
        }
        setGuardadoEnElTelefono(resumen);
      };
      if (typeof navigator !== "undefined" && navigator.onLine === false) return guardarEnElTelefono();
      let r: Awaited<ReturnType<typeof logFlight>>;
      try {
        r = await logFlight(fd);
      } catch (e) {
        if (esErrorDeRed(e, typeof navigator !== "undefined" ? navigator.onLine : undefined)) return guardarEnElTelefono();
        throw e;
      }
      if ("error" in r) {
        if (r.estado !== undefined && sePuedeEncolar({ ok: false, error: r.error, estado: r.estado })) return guardarEnElTelefono();
        setError(r.error);
        return;
      }
      notificar({
        tipo: "exito",
        titulo: "Vuelo cargado",
        detalle: [ruta === "LOCAL" ? "Local" : ruta.replace(" ", " → "), `${horas.toFixed(1)} h`, conInstructor === "si" ? "con instructor" : "solo"].join(" · "),
      });
      router.replace(r.id ? `/dashboard/history?nuevo=${encodeURIComponent(r.id)}` : "/dashboard/history");
    });
  }

  return (
    <form
      id="form-registrar-vuelo"
      onSubmit={(e) => {
        e.preventDefault();
        guardar();
      }}
      className="max-w-xl space-y-6 rounded-[2rem] border border-zinc-200 dark:border-white/10 bg-white dark:bg-carbon shadow-cal dark:shadow-none p-6 md:p-8 max-lg:bg-transparent! max-lg:dark:bg-transparent! max-lg:border-0 max-lg:shadow-none! max-lg:p-0 max-lg:space-y-[18px]"
    >
      {/* En el teléfono, el avión primero y con chips, como en el formulario de los pilotos. */}
      {aviones.length > 0 && !agregando && (
        <section className="lg:hidden flex flex-col gap-2">
          <p className="eyebrow">Avión</p>
          <div className="flex gap-2 overflow-x-auto [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
            {aviones.map((a) => (
              <button
                key={a.id}
                type="button"
                aria-pressed={a.id === avionId}
                onClick={() => setAvionId(a.id)}
                className={`shrink-0 h-11 px-3.5 rounded-xl data text-sm font-semibold transition-colors ${
                  a.id === avionId
                    ? "border-2 border-aviation-blue bg-blue-50 dark:bg-aviation-blue/15 text-blue-950 dark:text-white"
                    : "border border-zinc-200 dark:border-white/10 bg-white dark:bg-carbon text-zinc-700 dark:text-zinc-300"
                }`}
              >
                {a.registration}
              </button>
            ))}
            <button
              type="button"
              onClick={() => setAgregando(true)}
              aria-label="Agregar avión"
              className="shrink-0 h-11 w-11 rounded-xl border border-dashed border-zinc-300 dark:border-white/20 flex items-center justify-center text-zinc-500"
            >
              <Plus className="w-4 h-4" />
            </button>
          </div>
        </section>
      )}

      <div className="grid grid-cols-2 gap-4 max-lg:gap-2">
        <label className="space-y-2 col-span-2">
          <span className="text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1">Fecha</span>
          <input type="date" value={fecha} onChange={(e) => setFecha(e.target.value)} className={`${campo} [color-scheme:light] dark:[color-scheme:dark] max-lg:bg-white max-lg:dark:bg-carbon`} />
        </label>
        {([["Salida", salida, setSalida], ["Llegada", llegada, setLlegada]] as const).map(([et, valor, poner]) => (
          <div key={et} className="space-y-2 max-lg:space-y-1 max-lg:rounded-[14px] max-lg:border max-lg:border-zinc-200 max-lg:dark:border-white/10 max-lg:bg-white max-lg:dark:bg-carbon max-lg:px-3 max-lg:py-2.5">
            <label className="block space-y-2 max-lg:space-y-0">
              <span className="text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1 max-lg:ml-0 max-lg:text-[11px] max-lg:font-bold">{et} (hora local)</span>
              <input
                type="time"
                value={valor}
                onChange={(e) => poner(e.target.value)}
                className={`${campo} [color-scheme:light] dark:[color-scheme:dark] max-lg:border-0 max-lg:p-0 max-lg:rounded-none max-lg:font-mono max-lg:text-2xl`}
              />
            </label>
            <button
              type="button"
              onClick={() => poner(ahora())}
              className="lg:hidden mt-1 h-8 px-3 rounded-full bg-zinc-50 dark:bg-white/5 border border-zinc-200 dark:border-white/10 text-zinc-700 dark:text-zinc-300 text-xs font-bold active:scale-95 transition-transform"
            >
              Ahora
            </button>
          </div>
        ))}
      </div>

      {/* Lo que vio ADS-B ese día con ese avión (2.30.0). Este formulario va en hora local. */}
      <SugerenciaAdsb
        aircraftId={avionId}
        matricula={aviones.find((a) => a.id === avionId)?.registration}
        fecha={fecha}
        onAplicar={(v) => setAterrizajes(String(v.aterrizajes))}
        onUsarHoras={(v) => {
          setSalida(aLocal(v.takeoffUtc));
          setLlegada(aLocal(v.landingUtc));
        }}
      />

      <div className="max-lg:hidden rounded-2xl bg-zinc-50 dark:bg-carbon px-5 py-4 flex items-baseline justify-between">
        <span className="text-sm text-zinc-500 dark:text-zinc-400">Tiempo de vuelo</span>
        <span className="data text-2xl font-bold text-zinc-900 dark:text-white">{horas > 0 ? `${horas.toFixed(1).replace(".", ",")} h` : "—"}</span>
      </div>

      <div className={`space-y-2 ${!agregando && aviones.length > 0 ? "max-lg:hidden" : ""}`}>
        <span className="text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1">Avión</span>
        {!agregando && aviones.length > 0 ? (
          <div className="flex gap-2">
            <select value={avionId} onChange={(e) => setAvionId(e.target.value)} className={`${campo} flex-1`}>
              {aviones.map((a) => (
                <option key={a.id} value={a.id}>
                  {a.registration} · {a.type}
                </option>
              ))}
            </select>
            <button type="button" onClick={() => setAgregando(true)} className="shrink-0 rounded-2xl border border-zinc-200 dark:border-white/10 px-4 text-zinc-700 dark:text-zinc-300" aria-label="Agregar avión">
              <Plus className="w-4 h-4" />
            </button>
          </div>
        ) : (
          <div className="grid grid-cols-1 sm:grid-cols-[1fr_1fr_auto] gap-2">
            <input value={matricula} onChange={(e) => setMatricula(e.target.value)} placeholder="Matrícula, ej. LV-ABC" className={`${campo} uppercase`} />
            <input value={modelo} onChange={(e) => setModelo(e.target.value)} placeholder="Modelo, ej. C152" className={campo} />
            <button type="button" onClick={agregarAvion} disabled={pendiente} className="bg-aviation-cyan text-noche hover:bg-sky-300 font-semibold text-sm px-5 py-3 disabled:opacity-50 rounded-full">
              Agregar
            </button>
          </div>
        )}
      </div>

      <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
        <div className="space-y-2">
          <span className="text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1">¿Con quién?</span>
          <Selector opciones={[["si", "Con instructor"], ["no", "Solo"]]} valor={conInstructor} alCambiar={setConInstructor} />
        </div>
        <div className="space-y-2">
          <span className="text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1">¿Cuándo?</span>
          <Selector opciones={[["dia", "De día"], ["noche", "De noche"]]} valor={momento} alCambiar={setMomento} />
        </div>
      </div>

      <div className="space-y-3">
        <span className="text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1">Tipo de vuelo</span>
        <Selector opciones={[["local", "Local"], ["travesia", "Travesía"]]} valor={tipo} alCambiar={setTipo} />
        {tipo === "local" ? (
          <input value={desde} onChange={(e) => setDesde(e.target.value)} maxLength={4} placeholder="Aeródromo (opcional), ej. SADF" className={`${campo} uppercase`} />
        ) : (
          <div className="grid grid-cols-2 gap-2">
            <input value={desde} onChange={(e) => setDesde(e.target.value)} maxLength={4} placeholder="Desde, ej. SADF" className={`${campo} uppercase`} />
            <input value={hasta} onChange={(e) => setHasta(e.target.value)} maxLength={4} placeholder="Hasta, ej. SAZS" className={`${campo} uppercase`} />
          </div>
        )}
      </div>

      <label className="max-lg:hidden block space-y-2 max-w-[10rem]">
        <span className="text-xs font-medium text-zinc-500 dark:text-zinc-400 ml-1">Aterrizajes</span>
        <input type="number" min={0} value={aterrizajes} onChange={(e) => setAterrizajes(e.target.value)} className={campo} />
      </label>
      {/* En el teléfono, una fila con − y +: casi siempre se cambia de a uno. */}
      <div className="lg:hidden flex items-center gap-3 rounded-[14px] border border-zinc-200 dark:border-white/10 bg-white dark:bg-carbon pl-3.5 pr-3 py-1.5">
        <span className="flex-1 text-[15px] font-bold text-zinc-900 dark:text-white">Aterrizajes</span>
        {([[-1, "Un aterrizaje menos", Minus], [1, "Un aterrizaje más", Plus]] as const).map(([paso, etiqueta, Icono], i) => (
          <span key={paso} className="contents">
            {i === 1 && (
              <span className="data w-8 text-center text-lg font-bold text-zinc-900 dark:text-white">{Math.max(0, parseInt(aterrizajes, 10) || 0)}</span>
            )}
            <button
              type="button"
              aria-label={etiqueta}
              onClick={() => setAterrizajes(String(Math.max(0, (parseInt(aterrizajes, 10) || 0) + paso)))}
              className="w-11 h-10 rounded-[10px] border border-zinc-200 dark:border-white/10 flex items-center justify-center text-zinc-700 dark:text-zinc-300 active:scale-95 transition-transform"
            >
              <Icono className="w-4 h-4" strokeWidth={2.5} />
            </button>
          </span>
        ))}
      </div>

      {conSaldo && (
        <CamposDeCobro
          variante="alumno"
          tarifa={tarifa}
          tasas={tasas}
          alCambiarTarifa={setTarifa}
          alCambiarTasas={setTasas}
          horas={horas}
          costoDelAvion={avionId ? aviones.find((a) => a.id === avionId)?.cost_per_hour ?? 0 : undefined}
        />
      )}

      {guardadoEnElTelefono && (
        <div role="status" className="border-y border-amber-500/30 bg-amber-500/[0.06] py-4 space-y-2">
          <p className="text-sm font-bold text-white">Guardado en el teléfono: se carga solo cuando vuelva la señal</p>
          <p className="text-[13px] text-zinc-400">{guardadoEnElTelefono}. Hasta que se cargue no figura en tu bitácora; el aviso queda en el inicio y en la Bitácora.</p>
          <div className="flex gap-5 pt-1">
            <button type="button" className="text-xs font-bold text-aviation-cyan hover:underline" onClick={() => { claveRef.current = null; setTarifa(""); setTasas(""); setGuardadoEnElTelefono(null); }}>
              Cargar otro vuelo
            </button>
            <button type="button" className="text-xs font-bold text-zinc-300 hover:underline" onClick={() => router.push("/dashboard/history")}>
              Ir a la Bitácora
            </button>
          </div>
        </div>
      )}
      {error && <p ref={errorRef} role="alert" className="text-sm font-semibold text-red-600 dark:text-red-400">{error}</p>}

      <button
        type="submit"
        disabled={pendiente}
        className="max-lg:hidden w-full bg-zinc-900 dark:bg-white text-white dark:text-zinc-900 font-semibold text-sm py-5 rounded-2xl disabled:opacity-50 flex items-center justify-center"
      >
        {pendiente ? <Loader2 className="w-5 h-5 animate-spin" /> : "Guardar vuelo"}
      </button>

      {/* En el teléfono: el tiempo y Guardar, fijos abajo, en lugar de la barra de secciones. */}
      {montado &&
        createPortal(
          <div
            data-sin-barra-movil
            className="lg:hidden fixed inset-x-0 bottom-0 z-50 bg-white/95 dark:bg-black/90 backdrop-blur-xl border-t border-zinc-200 dark:border-white/10 px-4 pt-3 pb-[calc(env(safe-area-inset-bottom)+0.75rem)] flex items-center gap-3"
          >
            <div className="flex-1 min-w-0">
              <p className="text-[11px] font-bold text-zinc-500 dark:text-zinc-400">Tiempo de vuelo</p>
              <p className="data text-2xl font-semibold text-zinc-900 dark:text-white leading-tight">
                {horas > 0 ? horas.toFixed(1).replace(".", ",") : "—"}
                <span className="text-sm text-zinc-500 dark:text-zinc-400"> h</span>
              </p>
            </div>
            <button
              type="submit"
              form="form-registrar-vuelo"
              disabled={pendiente}
              className="h-12 px-6 rounded-full bg-aviation-blue text-white font-bold text-[15px] flex items-center gap-2 shadow-lg shadow-aviation-blue/30 active:scale-95 transition-transform disabled:opacity-50"
            >
              {pendiente && <Loader2 className="w-5 h-5 animate-spin" />}
              {pendiente ? "Guardando…" : "Guardar"}
            </button>
          </div>,
          document.body,
        )}
    </form>
  );
}
