"use client";

import CertificanteDelVuelo from "@/components/dashboard/CertificanteDelVuelo";
import { etiquetaFirma, nombreDeSello, type CertificanteBreve } from "@/lib/firmas-libro";
import RecorridoDelVuelo from "@/components/dashboard/RecorridoDelVuelo";
import { DESDE_RECORRIDOS } from "@/lib/recorrido";
import { esVueloDeAlumno } from "@/lib/licencias";
import { Flight, Aircraft } from "@/types";
import { updateFlight, deleteFlight, marcarCierreDeHoja } from "@/actions/flight";
import { ArrowRight, BookOpenCheck, Edit2, Landmark, Trash2, X, Check, Loader2, User, Users, Cloud, Monitor, Share2 } from "lucide-react";
import { useState, useTransition, useEffect, useRef } from "react";
import { motion, AnimatePresence, animate, useMotionValue, useTransform, type PanInfo } from "framer-motion";
import Link from "next/link";
import { calculateFlightDuration } from "@/lib/utils";
import { splitRoute } from "@/lib/route";
import { horasDeLaFila } from "@/lib/simulador";
import { importeEnCampo, pesos } from "@/lib/costos";
import CamposDeCobro from "@/components/dashboard/CamposDeCobro";
import { AUTORIDADES_CAD } from "@/lib/cad";
import { pendienteDeDdjj } from "@/lib/cad";

/*
  La fecha de la fila, escrita a mano y no con `toLocaleDateString`: este componente es
  cliente, y Node y Chrome no escriben igual el mes abreviado (invariante 1).
*/
const MESES_CORTOS = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
const DIAS_CORTOS = ["dom", "lun", "mar", "mié", "jue", "vie", "sáb"];
function fechaDeFila(iso: string) {
  const [a, m, d] = iso.slice(0, 10).split("-").map(Number);
  return { dia: String(d).padStart(2, "0"), mes: MESES_CORTOS[m - 1] ?? "", semana: DIAS_CORTOS[new Date(Date.UTC(a, m - 1, d)).getUTCDay()] };
}

/** Lo que se corre la fila al deslizarla a la izquierda: el ancho de las dos acciones. */
const ANCHO_ACCIONES = 152;

const PURPOSE_OPTIONS = [
  { value: "ACR", label: "ACR – Acrobacia" },
  { value: "ADAP", label: "ADAP – Adaptación" },
  { value: "AER", label: "AER – Aeroaplicación" },
  { value: "CI", label: "CI – Combate contra Incendios" },
  { value: "ENT", label: "ENT – Entrenamiento" },
  { value: "EXA", label: "EXA – Examen" },
  { value: "FOR", label: "FOR – Formación" },
  { value: "FOT", label: "FOT – Fotografía" },
  { value: "I", label: "I – Instructor (Impartición Instrucción)" },
  { value: "INST", label: "INST – Instrucción (Recepción Instrucción)" },
  { value: "IP", label: "IP – Inspector (Inspección de Pilotos o Alumnos)" },
  { value: "LA", label: "LA – Línea Aérea (RAAC 121)" },
  { value: "LP", label: "LP – Lanzamiento Paracaidistas" },
  { value: "N", label: "N – Transporte Aéreo no Regular (RAAC 135)" },
  { value: "PA", label: "PA – Prueba de Aeronaves" },
  { value: "READ", label: "READ – Readaptación" },
  { value: "RP", label: "RP – Remolque Planeadores" },
  { value: "SAN", label: "SAN – Sanitario" },
  { value: "TA", label: "TA – Trabajo Aéreo" },
  { value: "TAXI", label: "TAXI – Taxi Aéreo" },
  { value: "VO", label: "VO – Vuelo Oficial" },
  { value: "VP", label: "VP – Vuelo Privado" }
];

interface FlightCardProps {
  flight: Flight;
  aircraft: Aircraft | undefined;
  allAircraft: Aircraft[];
  /**
   * Lo que se cobró por este vuelo, o `null` si no hay cobro registrado.
   *
   * **Es el precio histórico, no una cuenta con el `cost_per_hour` de hoy.** En una
   * escuela el precio de la hora sube, y recalcular mostraría el valor actual sobre
   * un vuelo de hace seis meses. Ver `src/lib/costos.ts`.
   */
  costo?: number | null;
  /** Alumno piloto: no lleva libro de vuelo, así que no se le ofrece "cerrar la hoja". */
  alumno?: boolean;
  /** Modo saldo: al editar se le puede poner su tarifa y sus tasas (migración 063). */
  conSaldo?: boolean;
  /** Cuándo rindió la PPA: los vuelos anteriores se marcan "de alumno". Ver `lib/licencias.ts`. */
  fechaPpa?: string | null;
  /** Abrir ya en edición y traerlo a la vista: viene de "Corregir" en Pasar al CAD (`?editar=`). */
  editarAlAbrir?: boolean;
  /** Abrirlo y traerlo a la vista: viene del buscador (`?ver=`). */
  verAlAbrir?: boolean;
  /** Las personas con firma guardada (migración 048), para "Certificó" y "Firma en el PDF". */
  certificantes?: CertificanteBreve[];
}

export default function FlightCard({ flight, aircraft, allAircraft, costo = null, alumno = false, conSaldo = false, fechaPpa = null, editarAlAbrir = false, verAlAbrir = false, certificantes = [] }: FlightCardProps) {
  const [isOpen, setIsOpen] = useState(verAlAbrir);
  const [isEditing, setIsEditing] = useState(editarAlAbrir);
  const raiz = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!editarAlAbrir && !verAlAbrir) return;
    // Después de que la lista termina de entrar (sus grupos se animan al montar): antes,
    // el scroll se perdía y el vuelo quedaba abierto pero fuera de la vista.
    const t = setTimeout(() => raiz.current?.scrollIntoView({ block: "start" }), 400);
    return () => clearTimeout(t);
  }, [editarAlAbrir, verAlAbrir]);
  const [isPending, startTransition] = useTransition();
  const [origin, dest] = splitRoute(flight.route, "???");
  // Un simulador no tiene dos extremos —su ruta es una palabra, `LOCAL`— y su tiempo
  // total es cero a propósito. Por el camino del vuelo se leería "LOCAL → ??? · 0.0 h",
  // que parece un registro roto y es uno bien cargado.
  const enSimulador = Boolean(aircraft?.is_simulator);
  const deAlumno = esVueloDeAlumno(flight.date, fechaPpa);
  const horas = horasDeLaFila(flight, enSimulador);
  const fecha = fechaDeFila(flight.date);

  /*
    Deslizar la fila a la izquierda (3.4.0, sólo en pantallas táctiles angostas) muestra
    Editar y, si no está en el CAD, "Al CAD". Es un atajo: lo mismo está al abrir el vuelo.
    `tactil` arranca en false para que server y cliente dibujen lo mismo.
  */
  const [tactil, setTactil] = useState(false);
  useEffect(() => {
    const mq = window.matchMedia("(max-width: 767px) and (pointer: coarse)");
    const cambiar = () => setTactil(mq.matches);
    cambiar();
    mq.addEventListener("change", cambiar);
    return () => mq.removeEventListener("change", cambiar);
  }, []);
  const corrimiento = useMotionValue(0);
  // Las acciones sólo se ven mientras la fila está corrida: quietas, asomaban por el borde.
  const verAcciones = useTransform(corrimiento, (x) => (x < -1 ? 1 : 0));
  const arrastrado = useRef(false);
  const soltar = (_: unknown, info: PanInfo) => {
    const abrir = info.offset.x < -ANCHO_ACCIONES / 3 || info.velocity.x < -400;
    animate(corrimiento, abrir ? -ANCHO_ACCIONES : 0, { type: "spring", bounce: 0, duration: 0.3 });
  };
  const cerrarDeslizado = () => animate(corrimiento, 0, { type: "spring", bounce: 0, duration: 0.3 });

  // "Cerrar la hoja": el último renglón de su hoja en el libro de papel. Se marca al
  // instante y se deshace si el backend no lo toma.
  const [cierraHoja, setCierraHoja] = useState(Boolean(flight.cierra_hoja));
  const [marcandoHoja, startMarcarHoja] = useTransition();
  const alternarCierreDeHoja = (e: React.MouseEvent) => {
    e.stopPropagation();
    const nuevo = !cierraHoja;
    setCierraHoja(nuevo);
    startMarcarHoja(async () => {
      const result = await marcarCierreDeHoja(flight.id, nuevo);
      if (result?.error) {
        setCierraHoja(!nuevo);
        alert(result.error);
      }
    });
  };

  const [takeoffTime, setTakeoffTime] = useState(new Date(flight.takeoff).toISOString().substring(11, 16));
  const [landingTime, setLandingTime] = useState(new Date(flight.landing).toISOString().substring(11, 16));
  const [duration, setDuration] = useState(flight.duration.toString());
  const [avionEditado, setAvionEditado] = useState(flight.aircraft_id ?? "");
  const [tarifa, setTarifa] = useState(importeEnCampo(flight.tarifa_hora));
  const [tasas, setTasas] = useState(importeEnCampo(flight.tasas));

  useEffect(() => {
    if (isEditing && takeoffTime && landingTime) {
      const calculated = calculateFlightDuration(takeoffTime, landingTime);
      setDuration(calculated.toFixed(1));
    }
  }, [takeoffTime, landingTime, isEditing]);

  async function handleDelete(e: React.MouseEvent) {
    e.stopPropagation();
    if (confirm("¿Estás seguro de eliminar este registro?")) {
      startTransition(async () => {
        const result = await deleteFlight(flight.id);
        if (result?.error) alert(result.error);
      });
    }
  }

  async function handleUpdate(formData: FormData) {
    startTransition(async () => {
      const result = await updateFlight(formData);
      if (result?.error) {
        alert(result.error);
      } else {
        setIsEditing(false);
      }
    });
  }

  const logs = [
    { label: "PIC Día Loc", value: flight.pic_day_loc, icon: <User className="w-3 h-3" /> },
    { label: "PIC Día Trav", value: flight.pic_day_tra, icon: <User className="w-3 h-3" /> },
    { label: "PIC Noc Loc", value: flight.pic_night_loc, icon: <User className="w-3 h-3" /> },
    { label: "PIC Noc Trav", value: flight.pic_night_tra, icon: <User className="w-3 h-3" /> },
    { label: "SIC Día Loc", value: flight.sic_day_loc, icon: <Users className="w-3 h-3" /> },
    { label: "SIC Día Trav", value: flight.sic_day_tra, icon: <Users className="w-3 h-3" /> },
    { label: "SIC Noc Loc", value: flight.sic_night_loc, icon: <Users className="w-3 h-3" /> },
    { label: "SIC Noc Trav", value: flight.sic_night_tra, icon: <Users className="w-3 h-3" /> },
    { label: "IMC Piloto", value: flight.imc_pil, icon: <Cloud className="w-3 h-3" /> },
    { label: "IMC Copiloto", value: flight.imc_cop, icon: <Cloud className="w-3 h-3" /> },
    { label: "Capota", value: flight.capota, icon: <Monitor className="w-3 h-3" /> },
    { label: "Sim. Inst.", value: flight.sim_instructor, icon: <Monitor className="w-3 h-3" /> },
    { label: "Sim. Piloto", value: flight.sim_pil_en_inst, icon: <Monitor className="w-3 h-3" /> },
  ].filter(log => log.value && log.value > 0);

  if (isEditing) {
    return (
      <motion.div ref={raiz} initial={{ opacity: 0 }} animate={{ opacity: 1 }} className="scroll-mt-24 p-6 md:p-10 space-y-8 md:space-y-10 bg-zinc-50 dark:bg-carbon">
        <div className="flex items-center justify-between">
          <h3 className="text-xl md:text-2xl font-bold font-display text-zinc-900 dark:text-white tracking-tight">Editar registro</h3>
          <button onClick={() => setIsEditing(false)} className="p-2 bg-white dark:bg-zinc-800 border border-zinc-200 dark:border-zinc-700 rounded-full hover:bg-zinc-100 dark:hover:bg-zinc-700 transition-colors shadow-sm"><X className="w-4 h-4 text-zinc-500 dark:text-zinc-400" /></button>
        </div>

        <form action={handleUpdate} className="space-y-8 md:space-y-10">
          <input type="hidden" name="id" value={flight.id} />

          <div className="grid grid-cols-1 md:grid-cols-2 gap-x-12 gap-y-6 md:gap-y-8">
             <EditField label="Aircraft">
              <select name="aircraft_id" value={avionEditado} onChange={(e) => setAvionEditado(e.target.value)} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none focus:border-zinc-900 dark:focus:border-white transition-all font-bold">
                {allAircraft.map(ac => <option key={ac.id} value={ac.id} className="dark:bg-zinc-900">{ac.registration} ({ac.type})</option>)}
              </select>
            </EditField>
            <EditField label="Finalidad">
              <select name="purpose" defaultValue={flight.purpose || "VP"} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none focus:border-zinc-900 dark:focus:border-white transition-all font-bold">
                {PURPOSE_OPTIONS.map(opt => <option key={opt.value} value={opt.value} className="dark:bg-zinc-900">{opt.label}</option>)}
              </select>
            </EditField>
            <EditField label="Route"><input name="route" defaultValue={flight.route} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none uppercase font-bold focus:border-zinc-900 dark:focus:border-white transition-colors" /></EditField>
            <EditField label="Date"><input name="date" type="date" defaultValue={flight.date} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none font-bold focus:border-zinc-900 dark:focus:border-white transition-colors [color-scheme:light] dark:[color-scheme:dark]" /></EditField>
            <EditField label="Landings"><input name="landings" type="number" defaultValue={flight.landings} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none font-bold focus:border-zinc-900 dark:focus:border-white transition-colors" /></EditField>
            <EditField label="Takeoff (UTC)"><input name="takeoff" type="time" value={takeoffTime} onChange={(e) => setTakeoffTime(e.target.value)} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none font-bold focus:border-zinc-900 dark:focus:border-white transition-colors [color-scheme:light] dark:[color-scheme:dark]" /></EditField>
            <EditField label="Landing (UTC)"><input name="landing" type="time" value={landingTime} onChange={(e) => setLandingTime(e.target.value)} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none font-bold focus:border-zinc-900 dark:focus:border-white transition-colors [color-scheme:light] dark:[color-scheme:dark]" /></EditField>
            <EditField label="Duration"><input name="duration" step="0.1" type="number" value={duration} onChange={(e) => setDuration(e.target.value)} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none font-bold focus:border-zinc-900 dark:focus:border-white transition-colors" /></EditField>
            {/* Quién certifica el vuelo en el CAD (opcional, migración 032). El alumno no declara en el CAD. */}
            {!alumno && (
              <>
                <EditField label="Autoridad para el CAD">
                  <select name="cad_autoridad_id" defaultValue={flight.cad_autoridad_id ? String(flight.cad_autoridad_id) : ""} className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none focus:border-zinc-900 dark:focus:border-white transition-all font-bold">
                    <option value="" className="dark:bg-zinc-900">Sin cargar</option>
                    {AUTORIDADES_CAD.map((a) => <option key={a.id} value={a.id} className="dark:bg-zinc-900">{a.nombre.charAt(0) + a.nombre.slice(1).toLowerCase()}</option>)}
                  </select>
                </EditField>
                <EditField label="Nombre y apellido (CAD)"><input name="cad_autoridad_nombre" maxLength={120} defaultValue={flight.cad_autoridad_nombre ?? ""} placeholder="Quien certifica el vuelo" className="w-full bg-transparent border-b border-zinc-300 dark:border-zinc-700 py-2 text-sm md:text-base text-zinc-900 dark:text-white outline-none font-bold focus:border-zinc-900 dark:focus:border-white transition-colors" /></EditField>
                <CertificanteDelVuelo variante="tarjeta" certificantes={certificantes} certificanteId={flight.certificante_id} selloId={flight.certificante_sello_id} autoridadId={flight.cad_autoridad_id} firma={flight.certificante_firma} />
              </>
            )}
          </div>

          {/* Lo traído del CAD nunca cobra (migración 030): no se ofrece un precio que no haría nada. */}
          {conSaldo && !flight.traido_del_cad && (
            <div className="space-y-4 md:space-y-6 pt-4 border-t border-zinc-200 dark:border-white/10">
              <p className="text-xs font-semibold text-zinc-500 dark:text-zinc-400">Costo de este vuelo</p>
              <CamposDeCobro
                variante="tarjeta"
                tarifa={tarifa}
                tasas={tasas}
                alCambiarTarifa={setTarifa}
                alCambiarTasas={setTasas}
                horas={parseFloat(duration) || 0}
                costoDelAvion={allAircraft.find((a) => a.id === avionEditado)?.cost_per_hour ?? 0}
                descuento={{ tipo: flight.discount_type, monto: flight.discount_amount }}
                simulador={Boolean(allAircraft.find((a) => a.id === avionEditado)?.is_simulator)}
                cobrado={costo}
              />
            </div>
          )}

          <div className="space-y-4 md:space-y-6 pt-4 border-t border-zinc-200 dark:border-white/10">
            <p className="text-xs font-semibold text-zinc-500 dark:text-zinc-400">Desglose</p>
            <div className="grid grid-cols-2 md:grid-cols-4 ancho:grid-cols-6 gap-3 md:gap-4">
              <MiniEdit name="pic_day_loc" label="PIC Dia Loc" val={flight.pic_day_loc} />
              <MiniEdit name="pic_day_tra" label="PIC Dia Trav" val={flight.pic_day_tra} />
              <MiniEdit name="pic_night_loc" label="PIC Noc Loc" val={flight.pic_night_loc} />
              <MiniEdit name="pic_night_tra" label="PIC Noc Trav" val={flight.pic_night_tra} />
              <MiniEdit name="sic_day_loc" label="SIC Dia Loc" val={flight.sic_day_loc} />
              <MiniEdit name="sic_day_tra" label="SIC Dia Trav" val={flight.sic_day_tra} />
              <MiniEdit name="sic_night_loc" label="SIC Noc Loc" val={flight.sic_night_loc} />
              <MiniEdit name="sic_night_tra" label="SIC Noc Trav" val={flight.sic_night_tra} />
              <MiniEdit name="imc_pil" label="IMC Piloto" val={flight.imc_pil} />
              <MiniEdit name="imc_cop" label="IMC Copiloto" val={flight.imc_cop} />
              <MiniEdit name="capota" label="Capota" val={flight.capota} />
              <MiniEdit name="sim_instructor" label="Sim Inst" val={flight.sim_instructor} />
              <MiniEdit name="sim_pil_en_inst" label="Sim Piloto" val={flight.sim_pil_en_inst} />
            </div>
          </div>

          <div className="flex flex-col md:flex-row items-center justify-end gap-4 md:gap-6 pt-4">
            <button type="button" onClick={() => setIsEditing(false)} className="w-full md:w-auto text-sm font-semibold text-zinc-500 hover:text-zinc-900 dark:hover:text-white transition-colors">Cancelar</button>
            <button disabled={isPending} type="submit" className="bg-aviation-cyan text-noche hover:bg-sky-300 w-full md:w-auto font-semibold text-sm px-10 md:px-12 py-4 md:py-5 rounded-full flex items-center justify-center space-x-2 transition-opacity">{isPending ? <Loader2 className="w-4 h-4 animate-spin" /> : <Check className="w-4 h-4" />}<span>Confirmar cambios</span></button>
          </div>
        </form>
      </motion.div>
    );
  }

  return (
    <div ref={raiz} className="group scroll-mt-24">
      <div className="relative overflow-hidden">
      {tactil && (
        <motion.div className="absolute inset-y-0 right-0 flex" style={{ width: ANCHO_ACCIONES, opacity: verAcciones }}>
          <button
            type="button"
            onClick={() => { cerrarDeslizado(); setIsEditing(true); }}
            className="flex-1 flex flex-col items-center justify-center gap-1 bg-zinc-200 dark:bg-zinc-800 text-zinc-800 dark:text-zinc-100 text-xs font-bold"
          >
            <Edit2 className="w-4 h-4" aria-hidden="true" />
            Editar
          </button>
          {!flight.cad_vuelo_id && !enSimulador ? (
            <Link
              href="/dashboard/history/cad"
              className="flex-1 flex flex-col items-center justify-center gap-1 bg-aviation-blue text-white text-xs font-bold"
            >
              <Landmark className="w-4 h-4" aria-hidden="true" />
              Al CAD
            </Link>
          ) : (
            <button
              type="button"
              onClick={(e) => { cerrarDeslizado(); handleDelete(e); }}
              className="flex-1 flex flex-col items-center justify-center gap-1 bg-red-500 text-white text-xs font-bold"
            >
              <Trash2 className="w-4 h-4" aria-hidden="true" />
              Eliminar
            </button>
          )}
        </motion.div>
      )}
      {/* Ledger row */}
      <motion.div
        drag={tactil ? "x" : false}
        dragDirectionLock
        dragConstraints={{ left: -ANCHO_ACCIONES, right: 0 }}
        dragElastic={0.08}
        dragMomentum={false}
        style={{ x: corrimiento }}
        onDragStart={() => { arrastrado.current = true; }}
        onDragEnd={soltar}
        onClick={() => {
          if (arrastrado.current) { arrastrado.current = false; return; }
          if (corrimiento.get() < 0) { cerrarDeslizado(); return; }
          setIsOpen(!isOpen);
        }}
        className="relative bg-white dark:bg-carbon grid grid-cols-[40px_1fr_auto] md:grid-cols-[80px_130px_1fr_100px_104px] items-center gap-3 md:gap-4 px-4 md:px-6 py-3.5 md:py-4 cursor-pointer hover:bg-zinc-50 dark:hover:bg-zinc-900 transition-colors"
      >
        {/* Date: en el teléfono, el día grande y el de la semana abajo */}
        <div className="leading-tight">
          <span className="md:hidden flex flex-col items-center">
            <span className="data text-lg font-semibold text-zinc-900 dark:text-white leading-none">{fecha.dia}</span>
            <span className="text-[11px] font-semibold text-zinc-500 dark:text-zinc-400 mt-0.5">{fecha.semana}</span>
          </span>
          <span className="hidden md:inline text-xs font-medium text-zinc-500 dark:text-zinc-400 data">{fecha.dia} {fecha.mes}</span>
        </div>

        {/* Route (desktop column) */}
        <div className="hidden md:flex items-center gap-1.5 data font-bold text-zinc-900 dark:text-white text-sm">
          <Ruta origin={origin} dest={dest} enSimulador={enSimulador} />
        </div>

        {/* Aircraft / purpose (+ route on mobile) */}
        <div className="min-w-0">
          <div className="flex items-center gap-1.5 md:hidden data font-bold text-zinc-900 dark:text-white text-sm mb-0.5">
            <Ruta origin={origin} dest={dest} enSimulador={enSimulador} />
          </div>
          <div className="flex items-center gap-2 text-xs md:text-sm text-zinc-500 dark:text-zinc-400 truncate">
            <span className="data font-semibold text-zinc-700 dark:text-zinc-300 uppercase max-md:font-normal max-md:font-sans max-md:text-zinc-500 max-md:dark:text-zinc-400">{aircraft?.registration}</span>
            {/* En el teléfono, "LV-ABC · 3 aterrizajes"; la finalidad, al abrirlo. */}
            {!enSimulador && (
              <span className="md:hidden">· {flight.landings} {flight.landings === 1 ? "aterrizaje" : "aterrizajes"}</span>
            )}
            <span className="hidden sm:inline truncate">{aircraft?.type}</span>
            {flight.purpose && (
              <span className="max-md:hidden text-[10px] font-bold bg-zinc-100 dark:bg-white/10 text-zinc-600 dark:text-zinc-300 px-1.5 py-0.5 rounded uppercase flex-shrink-0">
                {flight.purpose}
              </span>
            )}
            {cierraHoja && (
              <span
                title="Es el último renglón de su hoja en el libro"
                className="inline-flex items-center gap-1 text-[10px] font-bold text-aviation-blue dark:text-aviation-cyan bg-aviation-blue/10 dark:bg-aviation-cyan/10 px-1.5 py-0.5 rounded flex-shrink-0"
              >
                <BookOpenCheck className="w-3 h-3" aria-hidden="true" />
                Cierra hoja
              </span>
            )}
            {!!flight.cad_vuelo_id &&
              (pendienteDeDdjj(flight.cad_estado) ? (
                <span
                  title="Está en el CAD de ANAC y le falta la declaración jurada"
                  className="inline-flex items-center gap-1 text-[10px] font-bold text-amber-700 dark:text-amber-400 bg-amber-500/10 px-1.5 py-0.5 rounded flex-shrink-0"
                >
                  <Landmark className="w-3 h-3" aria-hidden="true" />
                  Falta la DDJJ
                </span>
              ) : (
                <span
                  title="Ya está cargado en el CAD de ANAC"
                  className="inline-flex items-center gap-1 text-[10px] font-bold text-emerald-700 dark:text-emerald-400 bg-emerald-500/10 px-1.5 py-0.5 rounded flex-shrink-0"
                >
                  <Landmark className="w-3 h-3" aria-hidden="true" />
                  En el CAD
                </span>
              ))}
          </div>
        </div>

        {/* Duration */}
        <div className="text-right font-semibold md:font-bold text-[15px] md:text-lg text-zinc-900 dark:text-white data">
          <span className="md:hidden">{horas.toFixed(1).replace(".", ",")}</span>
          <span className="max-md:hidden">{horas.toFixed(1)}<span className="text-xs font-medium text-zinc-400 dark:text-zinc-600 ml-0.5">h</span></span>
        </div>

        {/* Actions */}
        <div className="hidden md:flex items-center justify-end gap-1 opacity-0 group-hover:opacity-100 transition-opacity">
          <button onClick={(e) => { e.stopPropagation(); setIsEditing(true); }} className="p-2 text-zinc-400 dark:text-zinc-500 hover:text-zinc-900 dark:hover:text-white rounded-full transition-all"><Edit2 className="w-3.5 h-3.5" /></button>
          {!enSimulador && (
            <Link href={`/dashboard/pilotos/publicar?vuelo=${flight.id}`} onClick={(e) => e.stopPropagation()} aria-label="Compartir en tu red" title="Compartir en tu red" className="p-2 text-zinc-400 dark:text-zinc-500 hover:text-aviation-blue dark:hover:text-aviation-cyan rounded-full transition-all"><Share2 className="w-3.5 h-3.5" /></Link>
          )}
          <button onClick={handleDelete} className="p-2 text-zinc-400 dark:text-zinc-500 hover:text-red-500 dark:hover:text-red-400 rounded-full transition-all"><Trash2 className="w-3.5 h-3.5" /></button>
        </div>
      </motion.div>
      </div>

      <AnimatePresence>
        {isOpen && (
          <motion.div initial={{ height: 0, opacity: 0 }} animate={{ height: "auto", opacity: 1 }} exit={{ height: 0, opacity: 0 }} transition={{ duration: 0.4, ease: [0.16, 1, 0.3, 1] }} className="overflow-hidden">
            <div className="px-4 md:px-6 pb-6 pt-1 space-y-5 bg-zinc-50/60 dark:bg-carbon">
              <div className="flex items-center gap-2 md:hidden pb-1">
                <button onClick={(e) => { e.stopPropagation(); setIsEditing(true); }} className="text-xs font-semibold text-zinc-500 dark:text-zinc-400 flex items-center gap-1"><Edit2 className="w-3 h-3" /> Editar</button>
                {!enSimulador && (
                  <>
                    <span className="text-zinc-300 dark:text-zinc-700">·</span>
                    <Link href={`/dashboard/pilotos/publicar?vuelo=${flight.id}`} onClick={(e) => e.stopPropagation()} className="text-xs font-semibold text-aviation-blue dark:text-aviation-cyan flex items-center gap-1"><Share2 className="w-3 h-3" /> Compartir</Link>
                  </>
                )}
                <span className="text-zinc-300 dark:text-zinc-700">·</span>
                <button onClick={handleDelete} className="text-xs font-semibold text-red-500 flex items-center gap-1"><Trash2 className="w-3 h-3" /> Eliminar</button>
              </div>
              <div className="grid grid-cols-2 md:grid-cols-4 gap-4 md:gap-8">
                <DetailItem label="Takeoff" value={new Date(flight.takeoff).toLocaleTimeString('es-AR', { hour: '2-digit', minute: '2-digit', hour12: false, timeZone: 'UTC' })} />
                <DetailItem label="Landing" value={new Date(flight.landing).toLocaleTimeString('es-AR', { hour: '2-digit', minute: '2-digit', hour12: false, timeZone: 'UTC' })} />
                <DetailItem label="Landings" value={`${flight.landings} ciclos`} />
                <DetailItem label="Tipo OACI" value={aircraft?.icao || "---"} />
                {/* Quién lo certificó y si su firma va sola en el PDF del libro (migración 048). */}
                {!alumno && flight.certificante_id && (
                  <DetailItem
                    label="Certificó"
                    value={`${(() => {
                      const p = certificantes.find((c) => c.id === flight.certificante_id);
                      return p ? nombreDeSello(p, p.sellos?.find((x) => x.id === flight.certificante_sello_id)) : "—";
                    })()} · firma ${etiquetaFirma(flight.certificante_firma)}`}
                  />
                )}
                {/* Sólo si hubo cobro: en modo `packs` el vuelo consume horas y no
                    pesos, y un "$ 0" sería inventar un precio que nadie pagó. */}
                {costo !== null && costo > 0 && (
                  <DetailItem
                    label="Costo"
                    value={[
                      pesos(costo),
                      flight.duration && costo > (flight.tasas ?? 0) ? `${pesos((costo - (flight.tasas ?? 0)) / flight.duration)}/h` : null,
                      flight.tasas ? `${pesos(flight.tasas)} de tasas` : null,
                    ].filter(Boolean).join(" · ")}
                  />
                )}
              </div>

              {/* El recorrido real, de ADS-B (2.30.0): sólo de vuelos desde que se graba. */}
              {!enSimulador && flight.date >= DESDE_RECORRIDOS && <RecorridoDelVuelo flightId={flight.id} />}

              {/* Para el libro en PDF: cerrar la hoja en este vuelo, como a veces se hace en
                  el de papel antes de llenarla. */}
              {deAlumno && (
                <p className="text-xs text-zinc-500 dark:text-zinc-400">
                  Vuelo de alumno: no cuenta para la PCA ni va al libro de vuelo.
                </p>
              )}
              {!alumno && !deAlumno && <button
                type="button"
                onClick={alternarCierreDeHoja}
                disabled={marcandoHoja}
                aria-pressed={cierraHoja}
                className={`inline-flex items-center gap-2 rounded-xl border px-3 py-2 text-xs font-semibold transition-colors disabled:opacity-60 ${
                  cierraHoja
                    ? "border-aviation-blue/30 dark:border-aviation-cyan/30 bg-aviation-blue/10 dark:bg-aviation-cyan/10 text-aviation-blue dark:text-aviation-cyan"
                    : "border-zinc-200 dark:border-white/10 bg-white dark:bg-white/[0.05] text-zinc-600 dark:text-zinc-300 hover:bg-zinc-50 dark:hover:bg-white/10"
                }`}
              >
                {marcandoHoja ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <BookOpenCheck className="w-3.5 h-3.5" />}
                {cierraHoja ? "Cierra la hoja del libro · deshacer" : "Cerrar la hoja del libro acá"}
              </button>}

              {logs.length > 0 && (
                <div className="space-y-2.5">
                  <p className="text-xs font-semibold text-zinc-500 dark:text-zinc-400">Desglose</p>
                  <div className="flex flex-wrap gap-2">
                    {logs.map((log, i) => (
                      <div key={i} className="flex items-center space-x-2 bg-white dark:bg-white/[0.05] px-3 py-1.5 rounded-xl border border-zinc-200 dark:border-white/10 shadow-sm">
                        <span className="text-zinc-500 dark:text-zinc-400">{log.icon}</span>
                        <span className="text-xs font-semibold text-zinc-900 dark:text-white">{log.label}:</span>
                        <span className="eyebrow">{log.value?.toFixed(1)}h</span>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

function DetailItem({ label, value }: { label: string, value: string }) {
  return (
    <div className="space-y-1">
      <p className="text-xs font-medium text-zinc-500 dark:text-zinc-400">{label}</p>
      <p className="text-lg font-display font-bold text-zinc-900 dark:text-white tracking-tight">{value}</p>
    </div>
  );
}

function EditField({ label, children }: { label: string, children: React.ReactNode }) {
  return (
    <div className="space-y-2 group">
      <label className="text-xs font-medium text-zinc-500 dark:text-zinc-400 group-focus-within:text-zinc-900 dark:group-focus-within:text-white transition-colors">{label}</label>
      {children}
    </div>
  );
}

function MiniEdit({ name, label, val }: { name: string, label: string, val: any }) {
  return (
    <div className="space-y-1">
      <label className="text-[11px] font-medium text-zinc-500 dark:text-zinc-400 block">{label}</label>
      <input type="number" step="0.1" name={name} defaultValue={val || ""} className="w-full bg-white dark:bg-carbon border border-zinc-200 dark:border-white/10 rounded-xl px-2 py-2 text-sm font-semibold text-zinc-900 dark:text-white outline-none focus:border-zinc-400 dark:focus:border-white/30 transition-colors shadow-sm" />
    </div>
  );
}

/**
 * La ruta del renglón: los dos extremos, o la palabra sola cuando fue un simulador.
 *
 * Está acá abajo y no repetida en línea porque el renglón la dibuja dos veces —una
 * columna propia en escritorio, apilada en el teléfono— y dos copias de la misma
 * condición son dos lugares donde arreglar el próximo caso.
 */
function Ruta({ origin, dest, enSimulador }: { origin: string; dest: string; enSimulador: boolean }) {
  // Un vuelo local cargado sin aeródromo (el de un alumno) es la palabra "LOCAL".
  if (!enSimulador && origin.toUpperCase() === "LOCAL") return <span>Local</span>;
  if (enSimulador) {
    return (
      <>
        <span className="text-[10px] font-bold uppercase tracking-wide text-zinc-500 dark:text-zinc-400 bg-zinc-100 dark:bg-white/10 px-1.5 py-0.5 rounded flex-shrink-0">
          Sim
        </span>
        <span className="truncate">{origin}</span>
      </>
    );
  }
  return (
    <>
      <span>{origin}</span>
      <ArrowRight className="w-3 h-3 text-zinc-300 dark:text-zinc-600 flex-shrink-0" />
      <span>{dest}</span>
    </>
  );
}
