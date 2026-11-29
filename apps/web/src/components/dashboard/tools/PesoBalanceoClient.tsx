"use client";

import { useMemo, useState, useTransition } from "react";
import { AlertTriangle, CheckCircle2, Pencil, Plus, Trash2 } from "lucide-react";
import { guardarPesoBalanceo } from "@/actions/peso-balanceo";
import {
  calcularPesoBalanceo,
  faltaEnPerfil,
  leerPerfil,
  perfilParaEmpezar,
  type Estacion,
  type PerfilPesoBalanceo,
  type ResultadoPB,
  type UnidadBrazo,
  type UnidadPeso,
} from "@/lib/peso-balanceo";

interface AvionPB {
  id: string;
  registration: string;
  type: string;
  fuel_capacity_l: number | null;
  peso_balanceo: unknown;
}

const ROTULO = "font-mono text-[10px] font-semibold uppercase tracking-[0.14em] text-zinc-500";
const CAMPO = "w-full rounded-xl bg-white/5 border border-white/15 px-3 py-2 text-base text-white tabular-nums focus:outline-none focus:border-aviation-cyan";

/** Un número escrito a mano: acepta coma decimal; vacío o raro es 0. */
const leerNumero = (t: string) => {
  const n = Number(t.replace(/\s/g, "").replace(",", "."));
  return Number.isFinite(n) ? n : 0;
};
const mostrar = (n: number, dec = 1) => (Math.round(n * 10 ** dec) / 10 ** dec).toLocaleString("es-AR", { maximumFractionDigits: dec });

function Numero({ valor, onCambio, etiqueta, unidad }: { valor: number; onCambio: (n: number) => void; etiqueta: string; unidad?: string }) {
  const [texto, setTexto] = useState(valor ? String(valor).replace(".", ",") : "");
  return (
    <label className="block min-w-0">
      <span className={ROTULO}>{etiqueta}</span>
      <span className="mt-1 flex items-center gap-1.5">
        <input
          value={texto}
          inputMode="decimal"
          onChange={(e) => {
            setTexto(e.target.value);
            onCambio(leerNumero(e.target.value));
          }}
          className={CAMPO}
        />
        {unidad && <span className="text-xs text-zinc-500 shrink-0">{unidad}</span>}
      </span>
    </label>
  );
}

export default function PesoBalanceoClient({ aviones, avionInicial, quemadoInicial }: { aviones: AvionPB[]; avionInicial: string | null; quemadoInicial: number | null }) {
  const [avionId, setAvionId] = useState(() => (aviones.some((a) => a.id === avionInicial) ? avionInicial! : aviones[0]?.id ?? ""));
  const avion = aviones.find((a) => a.id === avionId) ?? null;
  const guardado = useMemo(() => (avion ? leerPerfil(avion.peso_balanceo) : null), [avion]);
  const [perfiles, setPerfiles] = useState<Record<string, PerfilPesoBalanceo>>({});
  // Un avión sin datos arranca con las estaciones de un liviano y el tanque del Hangar como máximo.
  const inicial = useMemo((): PerfilPesoBalanceo => {
    const p = perfilParaEmpezar();
    const cap = avion?.fuel_capacity_l ?? null;
    return cap ? { ...p, estaciones: p.estaciones.map((e) => (e.combustible ? { ...e, max: cap } : e)) } : p;
  }, [avion]);
  const perfil = (avion && perfiles[avion.id]) ?? guardado ?? inicial;
  const [editando, setEditando] = useState(false);
  const mostrarEditor = editando || !guardado;
  const [cargas, setCargas] = useState<Record<string, number>>({});
  const [quemado, setQuemado] = useState(quemadoInicial ?? 0);
  const [mensaje, setMensaje] = useState<{ ok: boolean; texto: string } | null>(null);
  const [guardando, empezar] = useTransition();

  if (!aviones.length) {
    return <p className="text-sm text-zinc-400 max-w-2xl border-t border-white/10 pt-6">Primero agregá un avión en el Hangar.</p>;
  }

  const cambiar = (p: PerfilPesoBalanceo) => avion && setPerfiles((x) => ({ ...x, [avion.id]: p }));
  const cambiarEstacion = (i: number, e: Partial<Estacion>) => cambiar({ ...perfil, estaciones: perfil.estaciones.map((x, j) => (j === i ? { ...x, ...e } : x)) });
  const falta = faltaEnPerfil(perfil);
  const resultado = falta.length ? null : calcularPesoBalanceo(perfil, cargas, quemado);

  const guardar = () =>
    empezar(async () => {
      if (!avion) return;
      const r = await guardarPesoBalanceo(avion.id, perfil);
      if ("error" in r) setMensaje({ ok: false, texto: r.error });
      else {
        setMensaje({ ok: true, texto: "Guardado en el avión." });
        setEditando(false);
      }
    });

  return (
    <div className="space-y-10">
      {aviones.length > 1 && (
        <label className="block max-w-sm">
          <span className={ROTULO}>Avión</span>
          <select value={avionId} onChange={(e) => setAvionId(e.target.value)} className={`${CAMPO} mt-1`}>
            {aviones.map((a) => (
              <option key={a.id} value={a.id}>
                {a.registration} · {a.type}
              </option>
            ))}
          </select>
        </label>
      )}

      {/* La carga de hoy y la cuenta. */}
      {resultado && !mostrarEditor && (
        <section className="space-y-6 border-t border-white/10 pt-6">
          <div className="flex items-center justify-between gap-3">
            <h2 className="font-display text-2xl font-bold text-white">La carga de hoy</h2>
            <button onClick={() => setEditando(true)} className="h-10 px-4 rounded-full border border-white/15 text-sm font-semibold text-zinc-200 inline-flex items-center gap-1.5">
              <Pencil className="w-4 h-4" /> Datos del manual
            </button>
          </div>
          <div className="grid gap-4 sm:grid-cols-2 ancho:grid-cols-4">
            {perfil.estaciones.map((e) => (
              <Numero
                key={`${avionId}-${e.id}`}
                etiqueta={e.nombre}
                unidad={e.combustible ? "L" : perfil.unidadPeso}
                valor={cargas[e.id] ?? 0}
                onCambio={(n) => setCargas((c) => ({ ...c, [e.id]: n }))}
              />
            ))}
            <Numero key={`${avionId}-quemado`} etiqueta="Se quema en el vuelo" unidad="L" valor={quemado} onCambio={setQuemado} />
          </div>
          <Resultados r={resultado} perfil={perfil} />
        </section>
      )}

      {mostrarEditor && (
        <EditorManual
          key={avionId}
          perfil={perfil}
          onCambio={cambiar}
          onEstacion={cambiarEstacion}
          falta={falta}
          guardando={guardando}
          onGuardar={guardar}
          onCancelar={guardado ? () => setEditando(false) : null}
        />
      )}
      {mensaje && <p className={`text-sm ${mensaje.ok ? "text-emerald-400" : "text-red-400"}`}>{mensaje.texto}</p>}
      <p className="text-[11px] text-zinc-500 max-w-2xl leading-relaxed">
        Una ayuda para la cuenta: los datos son los del manual y la última pesada de tu avión, y los cargás vos. El combustible se pasa a peso con la densidad de la
        AVGAS (0,72 kg/L). Manda el manual del avión.
      </p>
    </div>
  );
}

function Resultados({ r, perfil }: { r: ResultadoPB; perfil: PerfilPesoBalanceo }) {
  const ok = r.avisos.length === 0;
  const fila = (nombre: string, e: ResultadoPB["despegue"]) => (
    <div className="rounded-2xl border border-white/10 px-4 py-3">
      <p className={ROTULO}>{nombre}</p>
      <p className="text-2xl font-bold tabular-nums text-white">
        {mostrar(e.peso)} <span className="text-sm text-zinc-500">{perfil.unidadPeso}</span>
      </p>
      <p className="text-sm tabular-nums text-zinc-300">
        CG {mostrar(e.cg, 3)} {perfil.unidadBrazo}
      </p>
      <p className={`mt-1 text-xs font-semibold ${e.dentro && !e.excedeMaximo ? "text-emerald-400" : "text-red-400"}`}>
        {e.excedeMaximo ? "Excede el máximo" : e.dentro ? "Dentro de la envolvente" : "Fuera de la envolvente"}
      </p>
    </div>
  );
  return (
    <div className="space-y-4">
      <div className={`flex items-start gap-2 rounded-2xl px-4 py-3 ${ok ? "bg-emerald-500/10 text-emerald-300" : "bg-red-500/10 text-red-300"}`}>
        {ok ? <CheckCircle2 className="w-5 h-5 shrink-0" /> : <AlertTriangle className="w-5 h-5 shrink-0" />}
        <div className="text-sm space-y-0.5">{ok ? <p>Dentro de los límites al despegue y al aterrizaje.</p> : r.avisos.map((a) => <p key={a}>{a}</p>)}</div>
      </div>
      <div className="grid gap-4 ancho:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.4fr)] sm:grid-cols-2">
        {fila("Despegue", r.despegue)}
        {fila("Aterrizaje", r.aterrizaje)}
        <Grafico perfil={perfil} r={r} />
      </div>
    </div>
  );
}

/** La envolvente con los dos puntos: el brazo en x, el peso en y. */
function Grafico({ perfil, r }: { perfil: PerfilPesoBalanceo; r: ResultadoPB }) {
  const puntos = [...perfil.envolvente, [r.despegue.cg, r.despegue.peso] as [number, number], [r.aterrizaje.cg, r.aterrizaje.peso] as [number, number]];
  const xs = puntos.map((p) => p[0]), ys = puntos.map((p) => p[1]);
  const [x0, x1] = [Math.min(...xs), Math.max(...xs)];
  const [y0, y1] = [Math.min(...ys), Math.max(...ys)];
  const mx = (x1 - x0) * 0.08 || 1, my = (y1 - y0) * 0.08 || 1;
  const W = 320, H = 200;
  const X = (x: number) => ((x - (x0 - mx)) / (x1 - x0 + 2 * mx)) * W;
  const Y = (y: number) => H - ((y - (y0 - my)) / (y1 - y0 + 2 * my)) * H;
  return (
    <figure className="rounded-2xl border border-white/10 p-3 sm:col-span-2 ancho:col-span-1">
      <svg viewBox={`0 0 ${W} ${H}`} className="w-full h-auto" role="img" aria-label="La envolvente del centro de gravedad con el despegue y el aterrizaje">
        <polygon points={perfil.envolvente.map(([x, y]) => `${X(x)},${Y(y)}`).join(" ")} fill="rgb(56 189 248 / 0.12)" stroke="#38bdf8" strokeWidth="1.5" />
        <line x1={X(r.despegue.cg)} y1={Y(r.despegue.peso)} x2={X(r.aterrizaje.cg)} y2={Y(r.aterrizaje.peso)} stroke="#a1a1aa" strokeDasharray="4 4" />
        <circle cx={X(r.despegue.cg)} cy={Y(r.despegue.peso)} r="5" fill={r.despegue.dentro && !r.despegue.excedeMaximo ? "#34d399" : "#f87171"} />
        <circle cx={X(r.aterrizaje.cg)} cy={Y(r.aterrizaje.peso)} r="4" fill="none" stroke={r.aterrizaje.dentro && !r.aterrizaje.excedeMaximo ? "#34d399" : "#f87171"} strokeWidth="2" />
      </svg>
      <figcaption className="mt-1 text-[11px] text-zinc-500">● despegue · ○ aterrizaje · brazo en {perfil.unidadBrazo}, peso en {perfil.unidadPeso}</figcaption>
    </figure>
  );
}

function EditorManual({
  perfil,
  onCambio,
  onEstacion,
  falta,
  guardando,
  onGuardar,
  onCancelar,
}: {
  perfil: PerfilPesoBalanceo;
  onCambio: (p: PerfilPesoBalanceo) => void;
  onEstacion: (i: number, e: Partial<Estacion>) => void;
  falta: string[];
  guardando: boolean;
  onGuardar: () => void;
  onCancelar: (() => void) | null;
}) {
  const up = perfil.unidadPeso, ub = perfil.unidadBrazo;
  return (
    <section className="space-y-6 border-t border-white/10 pt-6">
      <div>
        <h2 className="font-display text-2xl font-bold text-white">Datos del manual</h2>
        <p className="mt-1 text-sm text-zinc-400 max-w-2xl">
          Copialos del manual de tu avión y de la última pesada, en las unidades del manual. Se guardan en el avión y los cargás una sola vez.
        </p>
      </div>
      <div className="grid gap-4 grid-cols-2 sm:grid-cols-4 max-w-3xl">
        <label className="block">
          <span className={ROTULO}>Peso en</span>
          <select value={up} onChange={(e) => onCambio({ ...perfil, unidadPeso: e.target.value as UnidadPeso })} className={`${CAMPO} mt-1`}>
            <option value="kg">kg</option>
            <option value="lb">lb</option>
          </select>
        </label>
        <label className="block">
          <span className={ROTULO}>Brazo en</span>
          <select value={ub} onChange={(e) => onCambio({ ...perfil, unidadBrazo: e.target.value as UnidadBrazo })} className={`${CAMPO} mt-1`}>
            <option value="m">m</option>
            <option value="cm">cm</option>
            <option value="mm">mm</option>
            <option value="in">in</option>
          </select>
        </label>
        <Numero etiqueta="Peso vacío" unidad={up} valor={perfil.vacio.peso} onCambio={(n) => onCambio({ ...perfil, vacio: { ...perfil.vacio, peso: n } })} />
        <Numero etiqueta="Brazo vacío" unidad={ub} valor={perfil.vacio.brazo} onCambio={(n) => onCambio({ ...perfil, vacio: { ...perfil.vacio, brazo: n } })} />
        <Numero etiqueta="Máx. de despegue" unidad={up} valor={perfil.maxDespegue} onCambio={(n) => onCambio({ ...perfil, maxDespegue: n })} />
        <Numero etiqueta="Máx. de aterrizaje" unidad={up} valor={perfil.maxAterrizaje ?? 0} onCambio={(n) => onCambio({ ...perfil, maxAterrizaje: n || null })} />
      </div>

      <div className="space-y-3 max-w-3xl">
        <p className={ROTULO}>Estaciones de carga</p>
        {perfil.estaciones.map((e, i) => (
          <div key={e.id} className="grid grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)_minmax(0,1fr)_auto] gap-2 items-end">
            <label className="block min-w-0">
              <span className={ROTULO}>Nombre</span>
              <input value={e.nombre} onChange={(ev) => onEstacion(i, { nombre: ev.target.value })} className={`${CAMPO} mt-1`} />
            </label>
            <Numero etiqueta="Brazo" unidad={ub} valor={e.brazo} onCambio={(n) => onEstacion(i, { brazo: n })} />
            <Numero etiqueta={e.combustible ? "Máx. (L)" : "Máx."} valor={e.max ?? 0} onCambio={(n) => onEstacion(i, { max: n || null })} />
            <button
              onClick={() => onCambio({ ...perfil, estaciones: perfil.estaciones.filter((_, j) => j !== i) })}
              aria-label={`Sacar ${e.nombre}`}
              className="h-11 w-11 rounded-xl border border-white/15 text-zinc-400 inline-flex items-center justify-center"
            >
              <Trash2 className="w-4 h-4" />
            </button>
            <label className="col-span-4 flex items-center gap-2 text-xs text-zinc-400 -mt-1">
              <input type="checkbox" checked={!!e.combustible} onChange={(ev) => onEstacion(i, { combustible: ev.target.checked })} /> Es combustible (se carga en litros)
            </label>
          </div>
        ))}
        <button
          onClick={() => onCambio({ ...perfil, estaciones: [...perfil.estaciones, { id: `e${Date.now()}`, nombre: "Pasajeros atrás", brazo: 0 }] })}
          className="h-10 px-4 rounded-full border border-white/15 text-sm font-semibold text-zinc-200 inline-flex items-center gap-1.5"
        >
          <Plus className="w-4 h-4" /> Agregar una estación
        </button>
      </div>

      <div className="space-y-3 max-w-xl">
        <p className={ROTULO}>La envolvente del CG (los vértices, en orden)</p>
        {perfil.envolvente.map(([x, y], i) => (
          <div key={i} className="grid grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto] gap-2 items-end">
            <Numero etiqueta={`Brazo ${i + 1}`} unidad={ub} valor={x} onCambio={(n) => onCambio({ ...perfil, envolvente: perfil.envolvente.map((v, j) => (j === i ? [n, v[1]] : v)) })} />
            <Numero etiqueta={`Peso ${i + 1}`} unidad={up} valor={y} onCambio={(n) => onCambio({ ...perfil, envolvente: perfil.envolvente.map((v, j) => (j === i ? [v[0], n] : v)) })} />
            <button
              onClick={() => onCambio({ ...perfil, envolvente: perfil.envolvente.filter((_, j) => j !== i) })}
              aria-label={`Sacar el vértice ${i + 1}`}
              className="h-11 w-11 rounded-xl border border-white/15 text-zinc-400 inline-flex items-center justify-center"
            >
              <Trash2 className="w-4 h-4" />
            </button>
          </div>
        ))}
        <button onClick={() => onCambio({ ...perfil, envolvente: [...perfil.envolvente, [0, 0]] })} className="h-10 px-4 rounded-full border border-white/15 text-sm font-semibold text-zinc-200 inline-flex items-center gap-1.5">
          <Plus className="w-4 h-4" /> Agregar un vértice
        </button>
      </div>

      {falta.length > 0 && <p className="text-sm text-amber-300">Falta {falta.join(", ")}.</p>}
      <div className="flex gap-2">
        <button onClick={onGuardar} disabled={guardando || falta.length > 0} className="h-11 px-6 rounded-full bg-aviation-cyan text-noche text-sm font-bold disabled:opacity-40">
          {guardando ? "Guardando…" : "Guardar en el avión"}
        </button>
        {onCancelar && (
          <button onClick={onCancelar} className="h-11 px-4 rounded-full border border-white/15 text-sm font-semibold text-zinc-200">
            Volver a la carga
          </button>
        )}
      </div>
    </section>
  );
}
