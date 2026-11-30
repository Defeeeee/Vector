"use client";

import { Fragment } from "react";
import { AlertTriangle, CloudRain, Loader2 } from "lucide-react";
import { computeAltitude, windComponents } from "@/lib/aviation";
import type { Pista } from "@/lib/briefing";
import {
  categoria as categoriaDe,
  diaArgentina,
  franjasDelTaf,
  leerMetar,
  relojArgentina,
  horaArgentina,
  SIGNIFICADO,
  techoFt,
  textoNubes,
  textoViento,
  textoVisibilidad,
  type Categoria,
  type Condiciones,
} from "@/lib/clima-piloto";
import { frescura, horaDeObservacion } from "@/lib/frescura";
import { parsearTaf } from "@/lib/meteo-plan";

/**
 * El tiempo de un aeródromo para el piloto (3.61.0): el METAR leído en grande, el viento contra
 * cada cabecera, y el TAF como franjas en hora argentina. El texto crudo queda siempre a la vista
 * (el METAR) o a un toque (el TAF). Todo llega del navegador (`/api/weather`), así que las horas
 * relativas se calculan acá sin riesgo de hidratación.
 */

export interface DatosClima {
  metar: string;
  observadoEn?: string | null;
  taf?: string;
  category: string;
  nearestStation?: { icao: string; name: string; distanceNm: number } | null;
}

const TONO: Record<Categoria, { punto: string; texto: string }> = {
  VFR: { punto: "bg-emerald-400", texto: "text-emerald-400" },
  MVFR: { punto: "bg-sky-400", texto: "text-sky-400" },
  IFR: { punto: "bg-amber-400", texto: "text-amber-400" },
  LIFR: { punto: "bg-red-400", texto: "text-red-400" },
};

const esCategoria = (c: string | null | undefined): c is Categoria => c === "VFR" || c === "MVFR" || c === "IFR" || c === "LIFR";
const miles = (n: number) => String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ".");

function Rotulo({ children }: { children: React.ReactNode }) {
  return <p className="font-mono text-[10px] font-bold uppercase tracking-[0.14em] text-zinc-500">{children}</p>;
}

function Dato({ rotulo, valor, abajo, extra }: { rotulo: string; valor: string; abajo?: string | null; extra?: React.ReactNode }) {
  return (
    <div className="min-w-0 space-y-1.5">
      <Rotulo>{rotulo}</Rotulo>
      <div className="flex items-center gap-2.5">
        {extra}
        <p className="font-display text-[22px] leading-none font-bold tracking-tight text-white truncate">{valor}</p>
      </div>
      {abajo && <p className="text-[12px] leading-snug text-zinc-400">{abajo}</p>}
    </div>
  );
}

/** La rosa con la flecha que entra desde donde viene el viento. */
function RosaViento({ dirT, variaEntre }: { dirT: number | null; variaEntre: [number, number] | null }) {
  return (
    <svg viewBox="0 0 44 44" className="w-9 h-9 shrink-0" aria-hidden>
      <circle cx="22" cy="22" r="20" fill="none" stroke="currentColor" className="text-white/15" strokeWidth="1.5" />
      <text x="22" y="9" textAnchor="middle" className="fill-zinc-500" fontSize="6" fontFamily="monospace">N</text>
      {variaEntre && (
        <path
          d={arco(variaEntre[0], variaEntre[1])}
          fill="none"
          stroke="currentColor"
          className="text-aviation-cyan/35"
          strokeWidth="3"
        />
      )}
      {dirT !== null ? (
        <g transform={`rotate(${dirT} 22 22)`}>
          <line x1="22" y1="3" x2="22" y2="19" stroke="currentColor" className="text-aviation-cyan" strokeWidth="2.5" strokeLinecap="round" />
          <path d="M17.5 15.5 L22 22 L26.5 15.5 Z" fill="currentColor" className="text-aviation-cyan" />
        </g>
      ) : (
        <circle cx="22" cy="22" r="3" fill="currentColor" className="text-aviation-cyan" />
      )}
    </svg>
  );
}

function arco(a: number, b: number): string {
  const punto = (g: number) => {
    const r = ((g - 90) * Math.PI) / 180;
    return `${(22 + 20 * Math.cos(r)).toFixed(2)} ${(22 + 20 * Math.sin(r)).toFixed(2)}`;
  };
  const barrido = (((b - a) % 360) + 360) % 360;
  return `M ${punto(a)} A 20 20 0 ${barrido > 180 ? 1 : 0} 1 ${punto(b)}`;
}

/** "5" → "05": runways.tsv no trae el cero. */
const cabecera = (x: string) => x.replace(/^(\d)(?!\d)/, "0$1");

/** Cada cabecera con su viento de frente (o de cola) y su cruzado; la que conviene, primero. */
export function cabecerasConViento(pistas: Pista[], viento: NonNullable<Condiciones["viento"]>) {
  if (viento.dirT === null || viento.kt === 0) return [];
  return pistas
    .flatMap((p) => [
      { nombre: cabecera(p.le), rumboT: p.rumboT },
      { nombre: cabecera(p.he), rumboT: (p.rumboT + 180) % 360 },
    ])
    .map((c) => {
      const w = windComponents(c.rumboT, viento.dirT!, viento.kt);
      const r = viento.rafagaKt ? windComponents(c.rumboT, viento.dirT!, viento.rafagaKt) : null;
      return { ...c, frente: w.headwind, cruzado: Math.abs(w.crosswind), lado: w.crosswind >= 0 ? "derecha" : "izquierda", cruzadoRafaga: r ? Math.abs(r.crosswind) : null };
    })
    .sort((a, b) => b.frente - a.frente || a.cruzado - b.cruzado);
}

function VientoEnPistas({ pistas, viento, estimada }: { pistas: Pista[]; viento: NonNullable<Condiciones["viento"]>; estimada: boolean }) {
  if (viento.dirT === null || viento.kt === 0) {
    return <p className="text-[13px] text-zinc-400">{viento.kt === 0 ? "Calma: cualquier cabecera." : "Viento variable: no hay una cabecera que convenga."}</p>;
  }
  const cabeceras = cabecerasConViento(pistas, viento);
  const max = Math.max(viento.rafagaKt ?? viento.kt, 10);
  return (
    <div className="space-y-2.5">
      <div className="grid gap-x-8 gap-y-2.5 sm:grid-cols-2">
        {cabeceras.map((c, i) => {
          const cola = c.frente < -0.5;
          return (
            <div key={`${c.nombre}-${i}`} className="grid grid-cols-[2.75rem_1fr] items-center gap-3">
              <p className={`font-mono text-lg font-bold ${i === 0 ? "text-aviation-cyan" : "text-zinc-500"}`}>{c.nombre}</p>
              <div className="min-w-0 space-y-1">
                <div className="h-1.5 rounded-full bg-white/[0.06] overflow-hidden">
                  <div
                    className={`h-full rounded-full ${cola ? "bg-red-400/70" : i === 0 ? "bg-aviation-cyan" : "bg-zinc-500"}`}
                    style={{ width: `${Math.min(100, (Math.abs(c.frente) / max) * 100)}%` }}
                  />
                </div>
                <p className="text-[12px] leading-snug text-zinc-400">
                  <span className={cola ? "text-red-300" : "text-zinc-200"}>
                    {Math.round(Math.abs(c.frente))} kt {cola ? "de cola" : "de frente"}
                  </span>
                  {" · "}
                  {Math.round(c.cruzado)} kt cruzado {c.cruzado >= 0.5 ? `de la ${c.lado}` : ""}
                  {c.cruzadoRafaga !== null && Math.round(c.cruzadoRafaga) > Math.round(c.cruzado) ? ` (${Math.round(c.cruzadoRafaga)} con ráfaga)` : ""}
                  {i === 0 && <span className="ml-1.5 font-mono text-[10px] uppercase tracking-wider text-aviation-cyan">conviene</span>}
                </p>
              </div>
            </div>
          );
        })}
      </div>
      {estimada && <p className="text-[11px] text-zinc-500">El rumbo de la pista sale de su número y la variación magnética: ±5°.</p>}
    </div>
  );
}

function FilaTaf({ f, conDia }: { f: ReturnType<typeof franjasDelTaf>[number]; conDia: boolean }) {
  const cambio = f.tipo !== "BASE" && f.tipo !== "FM";
  const partes = [
    textoViento(f.cond.viento),
    textoVisibilidad(f.cond),
    textoNubes(f.cond),
    f.cond.tiempo.length ? f.cond.tiempo.join(", ") : f.cond.sinTiempo ? "termina el mal tiempo" : null,
  ].filter(Boolean);
  return (
    <div className={`grid grid-cols-[5.5rem_1fr] @xl:grid-cols-[8.5rem_6.5rem_1fr] gap-x-3 gap-y-1 py-3 border-t border-white/[0.06]`}>
      <p className="font-mono text-[12px] leading-snug text-zinc-300">
        {conDia && <span className="block text-[10px] uppercase tracking-wider text-zinc-500">{diaArgentina(f.desde)}</span>}
        {relojArgentina(f.desde)}–{diaArgentina(f.hasta) !== diaArgentina(f.desde) ? `${diaArgentina(f.hasta).split(" ")[0]} ` : ""}
        {relojArgentina(f.hasta)}
      </p>
      <p className={`hidden @xl:flex items-center gap-1.5 font-mono text-[11px] font-bold ${f.categoria ? TONO[f.categoria].texto : "text-zinc-500"}`}>
        {f.categoria && <span className={`w-2 h-2 rounded-full ${TONO[f.categoria].punto}`} />}
        {f.categoria ?? "—"}
      </p>
      <div className="min-w-0">
        <p className="text-[13px] leading-snug text-zinc-200">
          <span className={`mr-1.5 font-mono text-[10px] uppercase tracking-wider ${cambio ? "text-amber-400" : "text-zinc-500"}`}>{f.como}</span>
          <span className={`@xl:hidden mr-1.5 font-mono text-[10px] font-bold ${f.categoria ? TONO[f.categoria].texto : "text-zinc-500"}`}>{f.categoria}</span>
          {partes.length ? partes.join(" · ") : "Sin cambios que Vector sepa leer: mirá el original."}
        </p>
      </div>
    </div>
  );
}

export function ClimaAerodromo({
  datos,
  cargando,
  sinConsultar,
  pistas,
  elevacionFt,
  franjaGuardado,
}: {
  datos: DatosClima | null;
  cargando: boolean;
  sinConsultar: null | "sin-senal" | "fallo";
  pistas: Pista[];
  elevacionFt?: number;
  franjaGuardado?: React.ReactNode;
}) {
  const ahora = new Date();
  const hayMetar = !!datos && datos.metar !== "No disponible" && datos.metar.trim() !== "";
  const c = hayMetar ? leerMetar(datos!.metar) : null;
  const cat: Categoria | null = c ? (esCategoria(datos!.category) ? datos!.category : categoriaDe(c)) : null;
  const observado = hayMetar ? horaDeObservacion(datos!.observadoEn ?? null, datos!.metar, ahora) : null;
  const edad = frescura(observado, ahora);
  const techo = c ? techoFt(c) : null;
  const densidad =
    c && c.qnhHpa !== null && c.tempC !== null && elevacionFt !== undefined
      ? computeAltitude({ elevationFt: elevacionFt, qnhHpa: c.qnhHpa, oatC: c.tempC }).densityAltitude
      : null;

  const tafCrudo = datos?.taf && datos.taf !== "No disponible" ? datos.taf : null;
  const taf = tafCrudo ? parsearTaf(tafCrudo, (observado ?? ahora).toISOString()) : null;
  const franjas = taf ? franjasDelTaf(taf).filter((f) => f.hasta > ahora.getTime()) : [];

  return (
    <section className="space-y-7">
      <header className="flex flex-wrap items-end justify-between gap-x-6 gap-y-3">
        <div>
          <p className="eyebrow">Meteorología</p>
          <h3 className="text-2xl font-display font-bold text-white tracking-tight mt-1">El tiempo ahora</h3>
          {hayMetar && (
            <p className="mt-1 font-mono text-[11px] text-zinc-500">
              METAR de {datos!.nearestStation ? `${datos!.nearestStation.icao}, a ${datos!.nearestStation.distanceNm} NM` : "este aeródromo"}
              {edad && (
                <span className={edad.nivel === "fresco" ? "" : "text-amber-400"}>
                  {" · "}
                  {edad.texto}
                </span>
              )}
            </p>
          )}
        </div>
        {cat && (
          <div className="flex items-center gap-2.5">
            <span className={`w-2.5 h-2.5 rounded-full ${TONO[cat].punto}`} />
            <div>
              <p className={`font-mono text-sm font-bold ${TONO[cat].texto}`}>{cat}</p>
              <p className="text-[11px] text-zinc-500">{SIGNIFICADO[cat]}</p>
            </div>
          </div>
        )}
      </header>

      {franjaGuardado}

      {cargando ? (
        <p className="text-sm text-zinc-400 flex items-center gap-2">
          <Loader2 className="w-4 h-4 animate-spin" /> Consultando el METAR y el TAF…
        </p>
      ) : !hayMetar || !c ? (
        <p className="text-sm text-zinc-400">
          {sinConsultar === "sin-senal"
            ? "SIN SEÑAL · no se pudo consultar el METAR. Si este aeródromo emite METAR, revisalo cuando tengas señal."
            : sinConsultar === "fallo"
              ? "No se pudo consultar el METAR ahora. Probá de nuevo en un rato."
              : "Sin reporte para este aeródromo ni una estación cerca. La mayoría de los aeródromos chicos no emiten METAR."}
        </p>
      ) : (
        <>
          {datos!.nearestStation && (
            <p className="text-[13px] text-zinc-400">
              Este aeródromo no emite METAR: es el de <span className="text-zinc-200">{datos!.nearestStation.name}</span>, a {datos!.nearestStation.distanceNm} NM. El viento en las pistas es orientativo.
            </p>
          )}

          <div className="grid grid-cols-2 sm:grid-cols-3 ancho:grid-cols-5 gap-x-6 gap-y-6">
            <Dato
              rotulo="Viento"
              valor={textoViento(c.viento ? { ...c.viento, rafagaKt: null } : null) ?? "—"}
              abajo={
                c.viento?.rafagaKt
                  ? `Ráfagas de ${c.viento.rafagaKt} kt`
                  : c.viento?.variaEntre
                    ? `Varía de ${c.viento.variaEntre[0]}° a ${c.viento.variaEntre[1]}°`
                    : c.viento && c.viento.kt > 0
                      ? "Rumbo verdadero"
                      : null
              }
              extra={c.viento && c.viento.kt > 0 ? <RosaViento dirT={c.viento.dirT} variaEntre={c.viento.variaEntre} /> : null}
            />
            <Dato rotulo="Visibilidad" valor={c.visibilidadM === null ? "—" : c.visibilidadM >= 10000 ? "10 km+" : (textoVisibilidad(c) ?? "—")} abajo={c.cavok ? "CAVOK: sin nubes bajas ni mal tiempo" : null} />
            <Dato
              rotulo="Techo"
              valor={techo !== null ? `${miles(techo)} ft` : c.sinNubes || c.nubes.length ? "Sin techo" : "—"}
              abajo={c.nubes.length ? textoNubes(c) : null}
            />
            <Dato
              rotulo="Temperatura"
              valor={c.tempC !== null ? `${c.tempC}°` : "—"}
              abajo={c.rocioC !== null ? `Rocío ${c.rocioC}°${c.tempC !== null && c.tempC - c.rocioC <= 3 ? " · cerca de la niebla" : ""}` : null}
            />
            <Dato
              rotulo="QNH"
              valor={c.qnhHpa !== null ? `${c.qnhHpa}` : "—"}
              abajo={densidad !== null ? `Altitud de densidad ${miles(Math.round(densidad / 100) * 100)} ft` : c.qnhHpa !== null ? "hPa" : null}
            />
          </div>

          {c.tiempo.length > 0 && (
            <p className="flex items-center gap-2 text-[14px] text-amber-300">
              <CloudRain className="w-4 h-4 shrink-0" />
              {c.tiempo.map((t, i) => (i === 0 ? t[0].toUpperCase() + t.slice(1) : t)).join(", ")}
            </p>
          )}
          {c.nubes.some((n) => n.tipo === "CB") && (
            <p className="flex items-center gap-2 text-[14px] text-amber-300">
              <AlertTriangle className="w-4 h-4 shrink-0" /> Hay nubes de tormenta (CB) informadas.
            </p>
          )}

          {c.viento && (
            <div className="space-y-3 border-t border-white/[0.06] pt-6">
              <Rotulo>Viento en las pistas</Rotulo>
              {pistas.length ? (
                <VientoEnPistas pistas={pistas} viento={c.viento} estimada={pistas.some((p) => p.fuente === "estimada")} />
              ) : (
                <p className="text-[13px] text-zinc-500">No conocemos las pistas de este aeródromo para cruzarlas con el viento.</p>
              )}
            </div>
          )}

          <p className="font-mono text-[11px] leading-relaxed text-zinc-500 break-words select-all">{datos!.metar}</p>
        </>
      )}

      {!cargando && tafCrudo && (
        <div className="space-y-2 border-t border-white/[0.06] pt-6">
          <div className="flex flex-wrap items-baseline justify-between gap-2">
            <Rotulo>Pronóstico · TAF{taf ? ` ${taf.estacion}` : ""}</Rotulo>
            {taf && <p className="font-mono text-[11px] text-zinc-500">hasta {horaArgentina(taf.hasta)} · hora argentina</p>}
          </div>
          {taf && franjas.length > 0 ? (
            <div className="@container">
              {franjas.map((f, i) => (
                <Fragment key={i}>
                  <FilaTaf f={f} conDia={i === 0 || diaArgentina(f.desde) !== diaArgentina(franjas[i - 1].desde)} />
                </Fragment>
              ))}
            </div>
          ) : (
            <p className="text-[13px] text-zinc-400">{taf ? "El TAF ya venció." : "No pudimos leer este TAF: está abajo tal cual."}</p>
          )}
          <details className="pt-1">
            <summary className="cursor-pointer font-mono text-[11px] text-zinc-500 hover:text-zinc-300">el TAF original</summary>
            <p className="mt-2 font-mono text-[11px] leading-relaxed text-zinc-500 break-words select-all whitespace-pre-line">{tafCrudo}</p>
          </details>
        </div>
      )}

      {!cargando && hayMetar && (
        <p className="text-[11px] leading-relaxed text-zinc-500">
          VFR, MVFR, IFR y LIFR son la categoría de aviationweather.gov, no los mínimos VFR de la RAAC 91. Informativo: no lo uses como única fuente para decidir.
        </p>
      )}
    </section>
  );
}

/* ------------------------------------------- versión compacta (3.62.0) */

/**
 * El mismo METAR leído, en chico: para la tarjeta de cada aeródromo de la ruta (Mapa) y del plan
 * de vuelo. Cinco datos en una fila, el mal tiempo, la cabecera que conviene y nada más; el crudo
 * lo pone quien lo usa (cada pantalla tiene su forma de copiarlo o marcar que es guardado).
 */
export function MetarCompacto({
  metar,
  categoria,
  elevacionFt,
  pistas = [],
  estimada,
}: {
  metar: string;
  categoria?: string | null;
  elevacionFt?: number;
  pistas?: Pista[];
  estimada?: boolean;
}) {
  const c = leerMetar(metar);
  const cat: Categoria | null = esCategoria(categoria) ? categoria : categoriaDe(c);
  const techo = techoFt(c);
  const densidad =
    c.qnhHpa !== null && c.tempC !== null && elevacionFt !== undefined
      ? computeAltitude({ elevationFt: elevacionFt, qnhHpa: c.qnhHpa, oatC: c.tempC }).densityAltitude
      : null;
  const mejor = c.viento ? cabecerasConViento(pistas, c.viento)[0] : undefined;
  const datos: [string, string, string | null][] = [
    ["Viento", textoViento(c.viento ? { ...c.viento, rafagaKt: null } : null) ?? "—", c.viento?.rafagaKt ? `ráf. ${c.viento.rafagaKt}` : c.viento?.variaEntre ? `${c.viento.variaEntre[0]}–${c.viento.variaEntre[1]}°` : null],
    ["Visib.", c.visibilidadM === null ? "—" : c.visibilidadM >= 10000 ? "10 km+" : (textoVisibilidad(c) ?? "—"), null],
    ["Techo", techo !== null ? `${miles(techo)} ft` : c.sinNubes || c.nubes.length ? "Sin techo" : "—", null],
    ["Temp.", c.tempC !== null ? `${c.tempC}°` : "—", c.rocioC !== null ? `rocío ${c.rocioC}°` : null],
    ["QNH", c.qnhHpa !== null ? String(c.qnhHpa) : "—", densidad !== null ? `DA ${miles(Math.round(densidad / 100) * 100)}` : null],
  ];
  return (
    <div className="@container space-y-2.5">
      {cat && (
        <p className="flex items-center gap-2 text-[12px] text-zinc-400">
          <span className={`w-2 h-2 rounded-full ${TONO[cat].punto}`} />
          <span className={`font-mono font-bold ${TONO[cat].texto}`}>{cat}</span>
          <span>{SIGNIFICADO[cat]}</span>
        </p>
      )}
      <div className="grid grid-cols-3 @lg:grid-cols-5 gap-x-4 gap-y-2.5">
        {datos.map(([r, v, a]) => (
          <div key={r} className="min-w-0">
            <p className="font-mono text-[9px] font-bold uppercase tracking-[0.14em] text-zinc-500">{r}</p>
            <p className="font-display text-[15px] leading-tight font-bold text-white truncate">{v}</p>
            {a && <p className="font-mono text-[10px] text-zinc-500 truncate">{a}</p>}
          </div>
        ))}
      </div>
      {c.nubes.length > 0 && <p className="text-[12px] text-zinc-400">{textoNubes(c)}</p>}
      {(c.tiempo.length > 0 || c.nubes.some((n) => n.tipo === "CB")) && (
        <p className="flex items-center gap-1.5 text-[12px] text-amber-300">
          <CloudRain className="w-3.5 h-3.5 shrink-0" />
          {[...c.tiempo, ...(c.nubes.some((n) => n.tipo === "CB") ? ["nubes de tormenta (CB)"] : [])].map((t, i) => (i === 0 ? t[0].toUpperCase() + t.slice(1) : t)).join(", ")}
        </p>
      )}
      {mejor ? (
        <p className="text-[12px] text-zinc-300">
          Conviene la <span className="font-mono font-bold text-aviation-cyan">{mejor.nombre}</span>:{" "}
          <span className={mejor.frente < -0.5 ? "text-red-300" : ""}>
            {Math.round(Math.abs(mejor.frente))} kt {mejor.frente < -0.5 ? "de cola" : "de frente"}
          </span>
          , {Math.round(mejor.cruzado)} kt cruzado{mejor.cruzado >= 0.5 ? ` de la ${mejor.lado}` : ""}
          {mejor.cruzadoRafaga !== null && Math.round(mejor.cruzadoRafaga) > Math.round(mejor.cruzado) ? ` (${Math.round(mejor.cruzadoRafaga)} con ráfaga)` : ""}.
          {estimada && <span className="text-zinc-500"> Rumbo estimado de la pista, ±5°.</span>}
        </p>
      ) : (
        c.viento && c.viento.kt > 0 && c.viento.dirT !== null && pistas.length === 0 && (
          <p className="text-[11px] text-zinc-500">No conocemos las pistas de este aeródromo para cruzarlas con el viento.</p>
        )
      )}
    </div>
  );
}

/**
 * El TAF por franjas en hora argentina, con el original plegado. `alrededorDe` deja sólo lo que
 * vale a esa hora (el plan de vuelo: el TAF a la hora de la salida o de la llegada).
 */
export function TafEnFranjas({ crudo, referenciaIso, alrededorDe }: { crudo: string; referenciaIso: string; alrededorDe?: number }) {
  const taf = parsearTaf(crudo, referenciaIso);
  const ahora = Date.parse(referenciaIso);
  let franjas = taf ? franjasDelTaf(taf).filter((f) => f.hasta > ahora) : [];
  if (taf && alrededorDe !== undefined) {
    const vigente = [...franjas].reverse().find((f) => (f.tipo === "BASE" || f.tipo === "FM") && f.desde <= alrededorDe);
    franjas = franjas.filter(
      (f) =>
        f === vigente ||
        (f.tipo === "BECMG" && vigente && f.desde >= vigente.desde && f.desde <= alrededorDe) ||
        ((f.tipo === "TEMPO" || f.tipo === "PROB") && f.desde <= alrededorDe && alrededorDe < f.hasta),
    );
  }
  return (
    <div className="@container">
      {taf && franjas.length > 0 ? (
        franjas.map((f, i) => <FilaTaf key={i} f={f} conDia={i === 0 || diaArgentina(f.desde) !== diaArgentina(franjas[i - 1].desde)} />)
      ) : (
        <p className="text-[12px] text-zinc-400">{taf ? "El TAF no cubre esa hora." : "No pudimos leer este TAF: está abajo tal cual."}</p>
      )}
      <details className="pt-1">
        <summary className="cursor-pointer font-mono text-[11px] text-zinc-500 hover:text-zinc-300">el TAF original</summary>
        <p className="mt-2 font-mono text-[10px] leading-relaxed text-zinc-500 break-words select-all whitespace-pre-line">{crudo}</p>
      </details>
    </div>
  );
}
