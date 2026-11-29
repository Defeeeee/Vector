import { Clock } from "lucide-react";
import { notamSimple, type NotamSimple } from "@/lib/notam-simple";

/**
 * Un NOTAM en palabras simples con el original abajo, siempre (3.60.0, `lib/notam-simple.ts`). Si
 * no se reconoce, sólo el original, como antes. Lo que no le importa a un VFR (cartas IFR, el AIP,
 * teléfonos) va más tenue y con el original plegado.
 */
export function NotamEnSimple({ texto, original, tamano = "chico" }: { texto: string; original?: string; tamano?: "chico" | "normal" }) {
  const n = notamSimple(texto);
  const crudo = original || texto;
  const letra = tamano === "normal" ? "text-sm" : "text-[12px]";
  if (!n) {
    return <p className={`${letra} leading-relaxed text-zinc-700 dark:text-zinc-300 whitespace-pre-wrap break-words`}>{crudo}</p>;
  }
  return (
    <div className="space-y-1">
      <p className={`${letra} font-semibold leading-snug ${n.relevante ? "text-zinc-900 dark:text-white" : "text-zinc-500 dark:text-zinc-400"}`}>{n.titulo}</p>
      {n.detalle.length > 0 && <p className={`${letra} leading-snug text-zinc-600 dark:text-zinc-300`}>{n.detalle.join(" ")}</p>}
      {(n.horario || n.horarioSinLeer) && (
        <p className={`flex items-start gap-1.5 ${letra} leading-snug ${n.horario ? "text-aviation-cyan" : "text-amber-600 dark:text-amber-400"}`}>
          <Clock className="w-3.5 h-3.5 mt-[1px] shrink-0" />
          {n.horario ?? "Con días y horarios puntuales: mirá el original."}
        </p>
      )}
      {n.relevante ? (
        <p className="font-mono text-[10px] leading-relaxed text-zinc-400 dark:text-zinc-500 break-words">{crudo}</p>
      ) : (
        <details>
          <summary className="cursor-pointer font-mono text-[10px] text-zinc-400 dark:text-zinc-500 hover:text-zinc-700 dark:hover:text-zinc-300">el original</summary>
          <p className="mt-1 font-mono text-[10px] leading-relaxed text-zinc-400 dark:text-zinc-500 break-words">{crudo}</p>
        </details>
      )}
    </div>
  );
}

/** Qué se lee primero: lo que cierra algo, después lo que cambia cómo se opera, al final lo fijo. */
const ORDEN: Record<NotamSimple["tipo"], number> = {
  cierre: 0,
  pista: 0,
  actividad: 1,
  rodaje: 2,
  combustible: 2,
  luces: 3,
  radioayuda: 3,
  meteo: 3,
  horario: 4,
  obstaculo: 5,
  contacto: 6,
  bomberos: 6,
  carta: 7,
  aip: 7,
};

/**
 * Lo que le importa a un VFR primero, y los cierres antes que los obstáculos permanentes. Lo que
 * no se reconoce va entre lo relevante y lo que no (no se sabe qué es: no se lo esconde abajo).
 */
export function relevantesPrimero<T>(lista: T[], texto: (x: T) => string): T[] {
  const peso = (x: T) => {
    const n: NotamSimple | null = notamSimple(texto(x));
    if (!n) return 5.5;
    return n.relevante ? ORDEN[n.tipo] : 10 + ORDEN[n.tipo];
  };
  return lista
    .map((x, i) => ({ x, i, p: peso(x) }))
    .sort((a, b) => a.p - b.p || a.i - b.i)
    .map((e) => e.x);
}
