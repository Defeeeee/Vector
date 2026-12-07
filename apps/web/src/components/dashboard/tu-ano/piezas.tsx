"use client";

import { useEffect, useState, type ReactNode } from "react";
import { animate, motion, useReducedMotion } from "framer-motion";
import { formatearNumero, proyectarPuntos, type TuAno } from "@/lib/tu-ano";

/** Las piezas con las que se arman las historias de "Tu año en vuelo". */

/** Un número que sube contando. Con movimiento reducido (o sin animación posible) muestra el final. */
export function Contador({
  valor,
  decimales = 0,
  retraso = 0.25,
  className,
}: {
  valor: number;
  decimales?: number;
  retraso?: number;
  className?: string;
}) {
  const reducido = useReducedMotion();
  const [v, setV] = useState(reducido ? valor : 0);
  useEffect(() => {
    if (reducido) {
      setV(valor);
      return;
    }
    const c = animate(0, valor, { duration: 1.5, delay: retraso, ease: [0.16, 1, 0.3, 1], onUpdate: setV });
    return () => c.stop();
  }, [valor, reducido, retraso]);
  return (
    <>
      <span aria-hidden="true" className={className}>
        {formatearNumero(v, decimales)}
      </span>
      {/* El número final para quien lee la pantalla: el que sube no se anuncia. */}
      <span className="sr-only">{formatearNumero(valor, decimales)}</span>
    </>
  );
}

/** Entra de abajo con un fundido, escalonado por `retraso`. */
export function Aparece({ retraso = 0, children, className }: { retraso?: number; children: ReactNode; className?: string }) {
  const reducido = useReducedMotion();
  return (
    <motion.div
      className={className}
      initial={reducido ? false : { opacity: 0, y: 24 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.7, delay: retraso, ease: [0.16, 1, 0.3, 1] }}
    >
      {children}
    </motion.div>
  );
}

/** El rótulo chico en mono de arriba de cada historia. */
export function Rotulo({ children, color }: { children: ReactNode; color: string }) {
  return (
    <p className="font-mono text-[3.4cqw] font-semibold uppercase tracking-[0.18em]" style={{ color }}>
      {children}
    </p>
  );
}

/** El número enorme: display extrabold, apretado. */
export const NUMERO = "font-display font-extrabold leading-[0.9] tracking-[-0.07em] tabular-nums";
/** La frase corta de abajo. */
export const FRASE = "font-display font-bold text-[5.4cqw] leading-[1.18] tracking-[-0.02em] text-white/85 text-pretty";

const INICIALES = ["E", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"];

/** Las horas de cada mes, en barras. El mes más alto, en el color de la historia. */
export function BarrasPorMes({ horasPorMes, acento }: { horasPorMes: number[]; acento: string }) {
  const reducido = useReducedMotion();
  const max = Math.max(...horasPorMes, 0.1);
  const top = horasPorMes.indexOf(Math.max(...horasPorMes));
  return (
    <div className="w-full">
      <div className="flex items-end gap-[2.2cqw] h-[44cqw]" role="img" aria-label="Horas voladas por mes">
        {horasPorMes.map((h, i) => (
          <div key={i} className="flex-1 h-full flex items-end">
            <motion.div
              className="w-full rounded-t-[1.4cqw] origin-bottom"
              style={{ height: `${Math.max((h / max) * 100, h > 0 ? 3 : 0.8)}%`, background: i === top ? acento : "rgba(255,255,255,0.22)" }}
              initial={reducido ? false : { scaleY: 0 }}
              animate={{ scaleY: 1 }}
              transition={{ duration: 0.8, delay: 0.3 + i * 0.045, ease: [0.16, 1, 0.3, 1] }}
            />
          </div>
        ))}
      </div>
      <div className="flex gap-[2.2cqw] mt-[2cqw]">
        {INICIALES.map((l, i) => (
          <span key={i} className="flex-1 text-center font-mono text-[3cqw] font-semibold" style={{ color: i === top ? acento : "rgba(255,255,255,0.45)" }}>
            {l}
          </span>
        ))}
      </div>
    </div>
  );
}

/** Los aeródromos del año como puntos, sin mapa de fondo: la forma de tu año. */
export function MapaDePuntos({ mapa, base, acento }: { mapa: TuAno["mapa"]; base: string | null; acento: string }) {
  const reducido = useReducedMotion();
  const W = 320;
  const H = 300;
  const xy = proyectarPuntos(mapa.puntos, W, H, 30);
  const iBase = base ? mapa.puntos.findIndex((p) => p.codigo === base) : -1;
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="w-full h-auto" role="img" aria-label={`Mapa con ${mapa.puntos.length} aeródromos`}>
      {mapa.tramos.map(([a, b], i) => (
        <motion.line
          key={i}
          x1={xy[a].x} y1={xy[a].y} x2={xy[b].x} y2={xy[b].y}
          stroke={acento} strokeOpacity={0.45} strokeWidth={1.2}
          initial={reducido ? false : { pathLength: 0 }}
          animate={{ pathLength: 1 }}
          transition={{ duration: 0.9, delay: 0.5 + i * 0.06 }}
        />
      ))}
      {xy.map((p, i) => (
        <motion.circle
          key={mapa.puntos[i].codigo}
          cx={p.x} cy={p.y} r={i === iBase ? 6 : 3.6}
          fill={i === iBase ? acento : "#ffffff"}
          initial={reducido ? false : { opacity: 0, scale: 0 }}
          animate={{ opacity: 1, scale: 1 }}
          style={{ transformBox: "fill-box", transformOrigin: "center" }}
          transition={{ duration: 0.4, delay: 0.3 + i * 0.05 }}
        />
      ))}
      {iBase >= 0 && (
        <>
          <circle cx={xy[iBase].x} cy={xy[iBase].y} r={12} fill="none" stroke={acento} strokeOpacity={0.6} strokeWidth={1.2} />
          <text x={xy[iBase].x} y={xy[iBase].y - 18} textAnchor="middle" fill={acento} fontSize="11" fontWeight={600} style={{ fontFamily: "var(--font-mono-face), ui-monospace, monospace" }}>
            {mapa.puntos[iBase].codigo}
          </text>
        </>
      )}
    </svg>
  );
}

// ---------------------------------------------------------------------------------------------
// Desde la 3.64.0: lo que lo hace parecido a la imagen exportada y a los resúmenes de música
// (fondos que se mueven, titulares que entran por línea, la coma del número en color, rankings).
// ---------------------------------------------------------------------------------------------

/** Los colores de una historia: el fondo y tres manchas que flotan. */
export interface Paleta {
  base: string;
  manchas: [string, string, string];
}

/** El grano de película encima de todo, como la imagen exportada pero con textura. */
const GRANO =
  "url(\"data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='220' height='220'><filter id='n'><feTurbulence type='fractalNoise' baseFrequency='.85' numOctaves='2' stitchTiles='stitch'/></filter><rect width='100%' height='100%' filter='url(%23n)'/></svg>\")";

/**
 * El fondo "aurora": tres manchas desenfocadas que derivan despacio sobre el color base, y grano.
 * Con movimiento reducido quedan quietas.
 */
export function Aurora({ paleta }: { paleta: Paleta }) {
  const reducido = useReducedMotion();
  const recorridos = [
    { x: ["-18%", "12%", "-18%"], y: ["-10%", "14%", "-10%"], d: 17, lugar: "left-[-30%] top-[-15%]" },
    { x: ["14%", "-16%", "14%"], y: ["8%", "-12%", "8%"], d: 21, lugar: "right-[-35%] top-[30%]" },
    { x: ["-8%", "18%", "-8%"], y: ["10%", "-6%", "10%"], d: 25, lugar: "left-[-20%] bottom-[-25%]" },
  ];
  return (
    <div aria-hidden="true" className="absolute inset-0 overflow-hidden" style={{ background: paleta.base, transition: "background 0.6s" }}>
      {recorridos.map((r, i) => (
        <motion.div
          key={i}
          className={`absolute w-[95cqw] h-[95cqw] rounded-full ${r.lugar}`}
          style={{ background: `radial-gradient(circle, ${paleta.manchas[i]} 0%, transparent 68%)`, filter: "blur(6cqw)", transition: "background 0.8s" }}
          animate={reducido ? undefined : { x: r.x, y: r.y, scale: [1, 1.12, 1] }}
          transition={{ duration: r.d, repeat: Infinity, ease: "easeInOut" }}
        />
      ))}
      <div className="absolute inset-0 opacity-[0.11] mix-blend-overlay" style={{ backgroundImage: GRANO }} />
    </div>
  );
}

/**
 * Un titular que entra línea por línea desde abajo, cada una con su máscara (como los créditos de
 * una película). `acento` pinta las líneas cuyo índice esté en `pintadas`.
 */
export function Titular({
  lineas,
  className = "",
  retraso = 0.1,
  acento,
  pintadas = [],
}: {
  lineas: string[];
  className?: string;
  retraso?: number;
  acento?: string;
  pintadas?: number[];
}) {
  const reducido = useReducedMotion();
  return (
    <h2 className={`font-display font-extrabold tracking-[-0.055em] leading-[0.92] text-white ${className}`}>
      {lineas.map((l, i) => (
        <span key={i} className="block overflow-hidden pb-[0.06em] -mb-[0.06em]">
          <motion.span
            className="block"
            style={pintadas.includes(i) && acento ? { color: acento } : undefined}
            initial={reducido ? false : { y: "110%", rotate: 3 }}
            animate={{ y: "0%", rotate: 0 }}
            transition={{ duration: 0.85, delay: retraso + i * 0.09, ease: [0.16, 1, 0.3, 1] }}
          >
            {l}
          </motion.span>
        </span>
      ))}
    </h2>
  );
}

/**
 * El número como en la imagen exportada: la parte entera en blanco, la coma y el decimal en el
 * color de la historia, la unidad chica y gris. Sube contando.
 */
export function Cifra({
  valor,
  decimales = 0,
  acento,
  unidad,
  tam = "30cqw",
  retraso = 0.3,
}: {
  valor: number;
  decimales?: number;
  acento: string;
  unidad?: string;
  tam?: string;
  retraso?: number;
}) {
  const reducido = useReducedMotion();
  const [v, setV] = useState(reducido ? valor : 0);
  useEffect(() => {
    if (reducido) {
      setV(valor);
      return;
    }
    const c = animate(0, valor, { duration: 1.6, delay: retraso, ease: [0.16, 1, 0.3, 1], onUpdate: setV });
    return () => c.stop();
  }, [valor, reducido, retraso]);
  const [entero, decimal] = formatearNumero(v, decimales).split(",");
  return (
    <p className={`${NUMERO} text-white whitespace-nowrap`} style={{ fontSize: tam }}>
      <span aria-hidden="true">
        {entero}
        {decimal !== undefined && <span style={{ color: acento }}>,{decimal}</span>}
        {unidad && <span className="text-white/45 tracking-[-0.03em] ml-[0.06em]" style={{ fontSize: "0.3em" }}>{unidad}</span>}
      </span>
      <span className="sr-only">
        {formatearNumero(valor, decimales)} {unidad}
      </span>
    </p>
  );
}

/** Una cifra chica con su rótulo arriba y una línea fina, como la grilla de la imagen exportada. */
export function Dato({ rotulo, valor, decimales = 0, retraso = 0.4 }: { rotulo: string; valor: number | string; decimales?: number; retraso?: number }) {
  return (
    <Aparece retraso={retraso} className="border-t border-white/15 pt-[2.4cqw]">
      <p className="font-mono text-[2.9cqw] uppercase tracking-[0.18em] text-white/55">{rotulo}</p>
      {typeof valor === "number" ? (
        <Contador valor={valor} decimales={decimales} retraso={retraso} className={`${NUMERO} text-[11cqw] text-white block mt-[1cqw]`} />
      ) : (
        <p className={`${NUMERO} text-[11cqw] text-white mt-[1cqw]`}>{valor}</p>
      )}
    </Aparece>
  );
}

/** Una cinta que pasa sin fin, inclinada: los códigos de tus aeródromos, como un cartel de estadio. */
export function Cinta({ textos, acento, inclinacion = -5 }: { textos: string[]; acento: string; inclinacion?: number }) {
  const reducido = useReducedMotion();
  if (!textos.length) return null;
  const tira = Array.from({ length: Math.max(2, Math.ceil(12 / textos.length)) }, () => textos).flat();
  return (
    <div aria-hidden="true" className="-mx-[12cqw] overflow-hidden py-[2.2cqw]" style={{ background: acento, transform: `rotate(${inclinacion}deg)` }}>
      <motion.div
        className="flex w-max gap-[5cqw] font-display font-extrabold text-[8cqw] tracking-[-0.03em] text-[#0b0d10] leading-none"
        animate={reducido ? undefined : { x: ["0%", "-50%"] }}
        transition={{ duration: Math.max(10, tira.length * 1.6), repeat: Infinity, ease: "linear" }}
      >
        {[...tira, ...tira].map((t, i) => (
          <span key={i} className="flex items-center gap-[5cqw]">
            {t}
            <span className="w-[2.2cqw] h-[2.2cqw] rounded-full bg-[#0b0d10]/70" />
          </span>
        ))}
      </motion.div>
    </div>
  );
}

/** Un ranking como el "top" de un resumen de música: número grande, nombre, detalle y una barra. */
export function Ranking({
  filas,
  acento,
}: {
  filas: { titulo: string; detalle: string; valor: string; proporcion: number }[];
  acento: string;
}) {
  const reducido = useReducedMotion();
  return (
    <ol className="flex flex-col gap-[3.4cqw]">
      {filas.map((f, i) => (
        <motion.li
          key={f.titulo + i}
          className="grid grid-cols-[11cqw_1fr_auto] items-center gap-x-[3cqw]"
          initial={reducido ? false : { opacity: 0, x: 40 }}
          animate={{ opacity: 1, x: 0 }}
          transition={{ duration: 0.6, delay: 0.35 + i * 0.12, ease: [0.16, 1, 0.3, 1] }}
        >
          <span className={`${NUMERO} text-[11cqw]`} style={{ color: i === 0 ? acento : "rgba(255,255,255,0.35)" }}>{i + 1}</span>
          <div className="min-w-0">
            <p className={`font-display font-extrabold tracking-[-0.035em] leading-none text-white truncate ${i === 0 ? "text-[8.6cqw]" : "text-[6.6cqw]"}`}>{f.titulo}</p>
            <p className="font-mono text-[2.8cqw] uppercase tracking-[0.12em] text-white/55 mt-[1.2cqw] truncate">{f.detalle}</p>
            <div className="mt-[1.6cqw] h-[0.9cqw] rounded-full bg-white/10 overflow-hidden">
              <motion.div
                className="h-full rounded-full origin-left"
                style={{ background: i === 0 ? acento : "rgba(255,255,255,0.5)", width: `${Math.max(5, f.proporcion * 100)}%` }}
                initial={reducido ? false : { scaleX: 0 }}
                animate={{ scaleX: 1 }}
                transition={{ duration: 0.9, delay: 0.55 + i * 0.12, ease: [0.16, 1, 0.3, 1] }}
              />
            </div>
          </div>
          <span className="font-display font-bold text-[5cqw] tracking-[-0.02em] text-white/85 tabular-nums">{f.valor}</span>
        </motion.li>
      ))}
    </ol>
  );
}

/** El tramo del vuelo más largo: un arco punteado que se dibuja y un avión que lo recorre. */
export function ArcoDeRuta({ desde, hasta, acento }: { desde: string; hasta: string; acento: string }) {
  const reducido = useReducedMotion();
  const camino = "M 30 150 Q 160 10 290 150";
  return (
    <div className="w-full">
      <svg viewBox="0 0 320 175" className="w-full h-auto overflow-visible" aria-hidden="true">
        <path d={camino} fill="none" stroke="rgba(255,255,255,0.15)" strokeWidth={2} strokeDasharray="2 7" strokeLinecap="round" />
        <motion.path
          d={camino}
          fill="none"
          stroke={acento}
          strokeWidth={3}
          strokeLinecap="round"
          initial={reducido ? false : { pathLength: 0 }}
          animate={{ pathLength: 1 }}
          transition={{ duration: 2, delay: 0.4, ease: [0.65, 0, 0.35, 1] }}
        />
        <circle cx={30} cy={150} r={6} fill="#fff" />
        <motion.circle
          cx={290} cy={150} r={6} fill={acento}
          initial={reducido ? false : { scale: 0 }}
          animate={{ scale: 1 }}
          style={{ transformBox: "fill-box", transformOrigin: "center" }}
          transition={{ duration: 0.4, delay: 2.3 }}
        />
        {!reducido && (
          <motion.g
            initial={{ offsetDistance: "0%", opacity: 1 }}
            animate={{ offsetDistance: "100%", opacity: [1, 1, 0] }}
            transition={{ duration: 2, delay: 0.4, ease: [0.65, 0, 0.35, 1] }}
            style={{ offsetPath: `path("${camino}")`, offsetRotate: "auto 45deg" } as React.CSSProperties}
          >
            <path d="M-9 -1 L9 -9 L1 9 L0 1 Z" fill="#fff" transform="rotate(-90)" />
          </motion.g>
        )}
      </svg>
      <div className="flex justify-between font-mono text-[4cqw] font-semibold tracking-[0.08em] -mt-[1cqw]">
        <span className="text-white">{desde}</span>
        <span style={{ color: acento }}>{hasta}</span>
      </div>
    </div>
  );
}
