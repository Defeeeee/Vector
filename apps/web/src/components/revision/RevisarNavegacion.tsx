"use client";

import Link from "next/link";
import { useRef, useState } from "react";
import { LogoVector } from "@/components/Marca";
import {
  LARGO_COMENTARIO,
  LARGO_NOMBRE,
  anclaDePunto,
  anclaDeTramo,
  diaYHora,
  horasYMinutos,
  nombreCorto,
  numerados,
  rumbo,
  totales,
  type Ancla,
  type RevisionPublica,
} from "@/lib/revision";
import { horaUtc } from "@/lib/seguimiento-calculos";
import RevisionMapa from "./RevisionMapa";

/**
 * Lo que abre el instructor, sin cuenta: la navegación del alumno y dónde dejarle comentarios. En la compu, panel a
 * la izquierda y mapa a la derecha; en el teléfono, el mapa arriba. Sin cajas: bloques con la línea fina de arriba.
 */
const rotulo = "font-mono text-[11px] font-bold uppercase tracking-[0.14em]";
const cifra = (n: number | null, sufijo = "") => (n === null ? "—" : `${Math.round(n)}${sufijo}`);

export default function RevisarNavegacion({ token, inicial }: { token: string; inicial: RevisionPublica }) {
  const [revision, setRevision] = useState(inicial);
  const [nombre, setNombre] = useState("");
  const [texto, setTexto] = useState("");
  const [ancla, setAncla] = useState<Ancla | null>(null);
  const [enviando, setEnviando] = useState<"comentar" | "visto" | null>(null);
  const [aviso, setAviso] = useState<{ error: boolean; texto: string } | null>(null);
  const campo = useRef<HTMLTextAreaElement>(null);

  const { datos } = revision;
  const t = totales(datos.tramos);
  const salida = diaYHora(datos.salida);
  const conViento = datos.tramos.some((x) => x.viento_kt !== null);

  const elegir = (a: Ancla) => {
    setAncla(a);
    campo.current?.focus({ preventScroll: false });
  };

  async function mandar(accion: "comentar" | "visto") {
    if (!nombre.trim()) return setAviso({ error: true, texto: "Escribí tu nombre, así sabe quién sos." });
    if (accion === "comentar" && !texto.trim()) return setAviso({ error: true, texto: "Escribí el comentario." });
    setEnviando(accion);
    setAviso(null);
    try {
      const res = await fetch(`/api/revisar/${token}`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(accion === "visto" ? { accion, nombre, version: revision.version } : { accion, nombre, texto, ancla: ancla?.texto ?? null, lat: ancla?.lat ?? null, lon: ancla?.lon ?? null }),
      });
      const j = await res.json().catch(() => null);
      if (!res.ok || !j) return setAviso({ error: true, texto: j?.detail ?? "No se pudo mandar. Probá de nuevo." });
      setRevision(j as RevisionPublica);
      if (accion === "comentar") {
        setTexto("");
        setAncla(null);
      }
      setAviso({ error: false, texto: accion === "visto" ? `Listo: ${revision.nombre} va a ver que la miraste.` : "Comentario mandado." });
    } catch {
      setAviso({ error: true, texto: "Sin conexión: el comentario no se mandó." });
    } finally {
      setEnviando(null);
    }
  }

  return (
    <main className="dark flex h-[100dvh] w-full flex-col overflow-hidden bg-noche text-white lg:grid lg:grid-cols-[400px_1fr]">
      <div className="relative order-1 h-[42dvh] shrink-0 lg:order-2 lg:h-auto">
        <RevisionMapa revision={revision} elegida={ancla} onElegir={elegir} />
      </div>

      <section aria-label="La navegación" className="order-2 min-h-0 flex-1 overflow-y-auto overscroll-contain border-t border-white/15 px-5 pb-10 pt-5 lg:order-1 lg:border-r lg:border-t-0 lg:px-6 lg:pt-6">
        <p className={`${rotulo} text-aviation-cyan`}>Navegación para revisar</p>
        <h1 className="mt-1.5 text-2xl font-bold tracking-tight">{revision.nombre} quiere que la mires</h1>
        <p className="mt-1.5 font-mono text-sm text-white/80">{datos.puntos.map(nombreCorto).join(" ")}</p>
        {revision.version > 1 && <p className="mt-1.5 text-sm text-white/70">Versión {revision.version}, del {diaYHora(revision.updated_at)}. Los comentarios de antes siguen abajo.</p>}
        {revision.nota && <p className="mt-3 whitespace-pre-line border-l-2 border-aviation-cyan pl-3 text-base">{revision.nota}</p>}

        <Bloque titulo="El vuelo">
          <dl className="space-y-1.5 text-sm">
            {salida && <Fila k="Salida" v={`${salida} (${horaUtc(datos.salida)})`} />}
            <Fila k="Altitud" v={`${Math.round(datos.altitud_ft)} ft`} />
            {datos.avion_tipo && <Fila k="Avión" v={datos.avion_tipo} />}
            <Fila k="TAS" v={datos.tas_kt ? `${Math.round(datos.tas_kt)} kt` : "sin cargar"} />
            <Fila k="Consumo" v={datos.consumo_lph ? `${Math.round(datos.consumo_lph)} L/h` : "sin cargar"} />
            {datos.alternativa && <Fila k="Alternativa" v={datos.alternativa} />}
          </dl>
        </Bloque>

        <Bloque titulo="Tramo por tramo">
          <table className="w-full font-mono text-sm tabular-nums [&_td+td]:pl-2.5 [&_th+th]:pl-2.5">
            <thead>
              <tr className="text-right text-xs text-white/60">
                <th className="pb-1.5 text-left font-medium">Hasta</th>
                <th className="pb-1.5 font-medium">{datos.tramos.every((x) => x.magnetico) ? "Der. M" : "Der."}</th>
                <th className="pb-1.5 font-medium">NM</th>
                <th className="pb-1.5 font-medium">GS</th>
                <th className="pb-1.5 font-medium">Tiempo</th>
                <th className="pb-1.5 font-medium">L</th>
              </tr>
            </thead>
            <tbody>
              <tr className="border-t border-white/10">
                <td colSpan={6}>
                  <button type="button" className="min-h-11 w-full text-left font-bold" onClick={() => elegir(anclaDePunto(datos.puntos[0]))}>{nombreCorto(datos.puntos[0])}</button>
                </td>
              </tr>
              {datos.tramos.map((x, i) => (
                <tr key={i} className="border-t border-white/10 text-right">
                  <td className="text-left">
                    <button type="button" aria-label={`Comentar el tramo hasta ${nombreCorto(datos.puntos[i + 1])}`} className="min-h-11 w-full text-left font-bold" onClick={() => elegir(anclaDeTramo(datos, i)!)}>
                      {nombreCorto(datos.puntos[i + 1])}
                      {x.viento_kt !== null && x.viento_de !== null && <span className="block text-xs font-medium text-white/60">viento {rumbo(x.viento_de)}/{Math.round(x.viento_kt)}</span>}
                    </button>
                  </td>
                  <td>{rumbo(x.rumbo)}{x.magnetico ? "" : " V"}</td>
                  <td>{x.nm.toFixed(1)}</td>
                  <td>{cifra(x.gs)}</td>
                  <td>{horasYMinutos(x.minutos)}</td>
                  <td>{x.litros === null ? "—" : x.litros.toFixed(1)}</td>
                </tr>
              ))}
              <tr className="border-t border-white/25 text-right font-bold">
                <td className="py-2.5 text-left">Total</td>
                <td />
                <td>{t.nm.toFixed(1)}</td>
                <td />
                <td>{horasYMinutos(t.minutos)}</td>
                <td>{t.litros === null ? "—" : t.litros.toFixed(1)}</td>
              </tr>
            </tbody>
          </table>
          <p className="mt-2 text-xs text-white/60">
            Lo calculó Vector con los datos de {revision.nombre}{conViento ? " y el viento pronosticado" : ", sin viento"}. Sin reserva, rodaje ni ascenso.
          </p>
        </Bloque>

        <Bloque titulo={revision.comentarios.length ? `Comentarios (${revision.comentarios.length})` : "Comentarios"}>
          {revision.comentarios.length === 0 && <p className="text-sm text-white/75">Todavía no hay. Tocá un punto, un tramo o cualquier lugar del mapa para comentar ahí.</p>}
          <ol>
            {numerados(revision.comentarios).map((c) => (
              <li key={c.id} className="flex gap-3 border-t border-white/10 py-3 first:border-t-0 first:pt-0">
                <span className={`mt-0.5 w-5 shrink-0 font-mono text-sm font-bold ${c.resuelto_at ? "text-white/50" : "text-aviation-cyan"}`}>{c.numero}</span>
                <div className="min-w-0">
                  <p className="text-sm text-white/70">
                    <strong className="text-white">{c.nombre}</strong>
                    {c.ancla && <> · {c.ancla}</>} · {diaYHora(c.created_at)}
                    {c.version < revision.version && <> · versión {c.version}</>}
                    {c.resuelto_at && <> · corregido</>}
                  </p>
                  <p className="mt-0.5 whitespace-pre-line break-words text-base">{c.texto}</p>
                </div>
              </li>
            ))}
          </ol>
        </Bloque>

        <Bloque titulo="Dejale un comentario">
          <form
            onSubmit={(e) => {
              e.preventDefault();
              void mandar("comentar");
            }}
          >
            <label className="block text-sm text-white/75" htmlFor="rev-nombre">Tu nombre</label>
            <input id="rev-nombre" value={nombre} onChange={(e) => setNombre(e.target.value)} maxLength={LARGO_NOMBRE} autoComplete="name" className="mt-1 h-11 w-full border-b border-white/30 bg-transparent text-base outline-none focus:border-aviation-cyan" />
            <div className="mt-4 flex items-baseline justify-between gap-3">
              <label className="text-sm text-white/75" htmlFor="rev-texto">
                {ancla ? <>Sobre <strong className="text-aviation-cyan">{ancla.texto ?? "el lugar que tocaste"}</strong></> : "Sobre toda la navegación"}
              </label>
              {ancla && (
                <button type="button" onClick={() => setAncla(null)} className="min-h-11 text-sm font-semibold text-aviation-cyan">
                  Quitar el lugar
                </button>
              )}
            </div>
            <textarea ref={campo} id="rev-texto" value={texto} onChange={(e) => setTexto(e.target.value)} maxLength={LARGO_COMENTARIO} rows={3} className="mt-1 w-full resize-y border-b border-white/30 bg-transparent py-2 text-base outline-none focus:border-aviation-cyan" />
            <button type="submit" disabled={enviando !== null} className="mt-4 h-12 w-full rounded-full bg-aviation-cyan text-base font-bold text-noche disabled:opacity-50">
              {enviando === "comentar" ? "Mandando…" : "Mandar el comentario"}
            </button>
          </form>
          <p role="status" className={`mt-3 min-h-5 text-sm ${aviso?.error ? "text-red-300" : "text-white/85"}`}>{aviso?.texto}</p>
        </Bloque>

        <Bloque titulo="¿La miraste entera?">
          {revision.visto_at ? (
            <p className="text-base">
              La marcó como vista <strong>{revision.visto_por}</strong>, el {diaYHora(revision.visto_at)}.
            </p>
          ) : (
            <button type="button" disabled={enviando !== null} onClick={() => void mandar("visto")} className="h-12 w-full rounded-full border border-white/40 text-base font-bold disabled:opacity-50">
              {enviando === "visto" ? "Marcando…" : "Marcarla como vista"}
            </button>
          )}
          <p className="mt-2 text-xs text-white/60">Le avisa a {revision.nombre} que la miraste. No es una autorización ni un endoso, y Vector no verifica quién abre el link.</p>
        </Bloque>

        <footer className="mt-8 flex items-end justify-between gap-4 border-t border-white/10 pt-4">
          <p className="text-xs leading-snug text-white/60">
            El link vence el {diaYHora(revision.vence_at)?.slice(0, 5)}. <Link href="/legal/privacidad#revision" className="underline">Qué se guarda</Link>
          </p>
          <Link href="/" aria-label="Vector" className="shrink-0">
            <LogoVector className="h-5 w-auto" sobreOscuro />
          </Link>
        </footer>
      </section>
    </main>
  );
}

function Bloque({ titulo, children }: { titulo: string; children: React.ReactNode }) {
  return (
    <section className="mt-6 border-t border-white/10 pt-4">
      <h2 className={`${rotulo} mb-2.5 text-white/60`}>{titulo}</h2>
      {children}
    </section>
  );
}

function Fila({ k, v }: { k: string; v: string }) {
  return (
    <div className="flex justify-between gap-4">
      <dt className="text-white/70">{k}</dt>
      <dd className="text-right font-mono">{v}</dd>
    </div>
  );
}
