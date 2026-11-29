"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Eraser, PenLine, Trash2 } from "lucide-react";

/**
 * La piernera para escribir a mano en vuelo (3.56.0): con el dedo o con el Apple Pencil, sobre una
 * hoja con renglones para lo que se anota siempre (ATIS, QNH, pista, autorización, transponder).
 *
 * - **El lápiz manda**: si se escribió con un lápiz, los toques del dedo no dibujan (la palma
 *   apoyada en la pantalla no ensucia la hoja).
 * - El trazo se afina o se engorda con la presión del lápiz.
 * - Se guarda en el dispositivo (`localStorage`, como imagen) con la hora en que empezó el vuelo:
 *   si iOS cierra la app, al volver la hoja sigue ahí; un vuelo nuevo arranca con la hoja en blanco.
 */
export const RENGLONES_PIERNERA = ["ATIS", "QNH", "Pista", "Autorización", "Transponder", "Notas"];
const CLAVE = "vector-piernera";

export default function PierneraDibujo({ vuelo, alto }: { vuelo: number | null; alto: number }) {
  const lienzo = useRef<HTMLCanvasElement>(null);
  const caja = useRef<HTMLDivElement>(null);
  const [goma, setGoma] = useState(false);
  const hayLapiz = useRef(false);
  const ultimo = useRef<{ x: number; y: number } | null>(null);
  const guardarA = useRef<ReturnType<typeof setTimeout> | null>(null);
  const clave = `${CLAVE}-${vuelo ?? "suelta"}`;

  // El lienzo a la resolución de la pantalla, y lo guardado encima.
  const preparar = useCallback(() => {
    const c = lienzo.current;
    const k = caja.current;
    if (!c || !k) return;
    const escala = window.devicePixelRatio || 1;
    const ancho = k.clientWidth;
    c.width = Math.round(ancho * escala);
    c.height = Math.round(alto * escala);
    c.style.width = `${ancho}px`;
    c.style.height = `${alto}px`;
    const ctx = c.getContext("2d");
    if (!ctx) return;
    ctx.setTransform(escala, 0, 0, escala, 0, 0);
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    let guardado: string | null = null;
    try {
      guardado = localStorage.getItem(clave);
    } catch {}
    if (guardado) {
      const img = new Image();
      img.onload = () => ctx.drawImage(img, 0, 0, ancho, alto);
      img.src = guardado;
    }
  }, [alto, clave]);

  useEffect(() => {
    preparar();
    // Las hojas de vuelos viejos no se acumulan: queda sólo la del vuelo de ahora.
    try {
      for (let i = localStorage.length - 1; i >= 0; i--) {
        const k = localStorage.key(i);
        if (k && k.startsWith(`${CLAVE}-`) && k !== clave) localStorage.removeItem(k);
      }
    } catch {}
  }, [preparar, clave]);

  const guardar = () => {
    if (guardarA.current) clearTimeout(guardarA.current);
    guardarA.current = setTimeout(() => {
      try {
        if (lienzo.current) localStorage.setItem(clave, lienzo.current.toDataURL("image/png"));
      } catch {}
    }, 400);
  };

  const punto = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  };
  const dibuja = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (e.pointerType === "pen") hayLapiz.current = true;
    return !(hayLapiz.current && e.pointerType === "touch");
  };

  const bajar = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!dibuja(e)) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    ultimo.current = punto(e);
  };
  const mover = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!ultimo.current || !dibuja(e)) return;
    const ctx = lienzo.current?.getContext("2d");
    if (!ctx) return;
    const p = punto(e);
    const presion = e.pointerType === "pen" && e.pressure > 0 ? e.pressure : 0.5;
    ctx.globalCompositeOperation = goma ? "destination-out" : "source-over";
    ctx.strokeStyle = "#f4f4f5";
    ctx.lineWidth = goma ? 22 : 1.2 + presion * 2.6;
    ctx.beginPath();
    ctx.moveTo(ultimo.current.x, ultimo.current.y);
    ctx.lineTo(p.x, p.y);
    ctx.stroke();
    ultimo.current = p;
  };
  const subir = () => {
    if (!ultimo.current) return;
    ultimo.current = null;
    guardar();
  };

  const borrarTodo = () => {
    if (!window.confirm("¿Borrar todo lo escrito en la piernera?")) return;
    const c = lienzo.current;
    c?.getContext("2d")?.clearRect(0, 0, c.width, c.height);
    try {
      localStorage.removeItem(clave);
    } catch {}
  };

  const herramienta = "h-10 px-3.5 rounded-full border text-sm font-semibold inline-flex items-center gap-1.5";
  return (
    <div className="space-y-2">
      <div className="flex items-center gap-2">
        <button onClick={() => setGoma(false)} aria-pressed={!goma} className={`${herramienta} ${!goma ? "border-aviation-cyan text-aviation-cyan" : "border-white/15 text-zinc-300"}`}>
          <PenLine className="w-4 h-4" /> Lápiz
        </button>
        <button onClick={() => setGoma(true)} aria-pressed={goma} className={`${herramienta} ${goma ? "border-aviation-cyan text-aviation-cyan" : "border-white/15 text-zinc-300"}`}>
          <Eraser className="w-4 h-4" /> Goma
        </button>
        <button onClick={borrarTodo} aria-label="Borrar la piernera" className={`${herramienta} ml-auto border-white/15 text-zinc-400`}>
          <Trash2 className="w-4 h-4" />
        </button>
      </div>
      <div ref={caja} className="relative rounded-xl border border-white/15 bg-[#101419] overflow-hidden" style={{ height: alto }}>
        {/* Los renglones: debajo del lienzo, no se borran con la goma. */}
        <div aria-hidden="true" className="absolute inset-0 flex flex-col">
          {RENGLONES_PIERNERA.map((r) => (
            <div key={r} className="flex-1 border-b border-white/[0.07] px-2 pt-1 font-mono text-[9px] uppercase tracking-[0.14em] text-zinc-600">
              {r}
            </div>
          ))}
        </div>
        <canvas
          ref={lienzo}
          aria-label="Piernera: escribí con el dedo o el lápiz"
          className="absolute inset-0 touch-none"
          onPointerDown={bajar}
          onPointerMove={mover}
          onPointerUp={subir}
          onPointerCancel={subir}
          onPointerLeave={subir}
        />
      </div>
      <p className="text-[11px] text-zinc-500">Queda en este dispositivo hasta el próximo vuelo. Con el Apple Pencil, la palma apoyada no escribe.</p>
    </div>
  );
}
