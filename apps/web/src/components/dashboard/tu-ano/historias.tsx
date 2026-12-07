import type { ReactNode } from "react";
import Link from "next/link";
import { formatearNumero, VUELTA_AL_MUNDO_NM, type TuAno } from "@/lib/tu-ano";
import ExportarImagen from "./ExportarImagen";
import { Moon, Sun, Sunrise, Sunset } from "lucide-react";
import { Aparece, ArcoDeRuta, BarrasPorMes, Cifra, Cinta, Contador, Dato, FRASE, MapaDePuntos, NUMERO, Ranking, Rotulo, Titular, type Paleta } from "./piezas";

/**
 * Las historias de "Tu año en vuelo": cada una una idea, con su fondo y su acento. **Cada
 * frase sale de los números**: si el dato no está, la historia no se arma.
 */

export interface Historia {
  id: string;
  /** El fondo "aurora" (3.64.0): el color base y tres manchas que flotan. */
  paleta: Paleta;
  acento: string;
  /** Con auto-avance. La del cierre se queda hasta que el piloto la cierre. */
  auto: boolean;
  contenido: ReactNode;
}

const NOCHE = "#0b0d10";
/** Una paleta oscura con el acento de la historia: fondo casi negro y tres manchas del mismo tono. */
const paleta = (base: string, a: string, b: string, c: string): Paleta => ({ base, manchas: [a, b, c] });
const mayuscula = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const horasTxt = (h: number) => formatearNumero(h, 1);

function Pantalla({ rotulo, acento, children, pie }: { rotulo: string; acento: string; children: ReactNode; pie?: ReactNode }) {
  return (
    <div className="relative flex flex-col h-full px-[8cqw] pt-[24cqw] pb-[10cqw]">
      <Aparece>
        <Rotulo color={acento}>{rotulo}</Rotulo>
      </Aparece>
      <div className="flex-1 min-h-0 flex flex-col justify-center gap-[6cqw]">{children}</div>
      {pie && <Aparece retraso={1.1}>{pie}</Aparece>}
    </div>
  );
}

export function historiasDe(t: TuAno, anios: number[]): Historia[] {
  if (t.vuelos === 0) {
    return [
      {
        id: "vacio",
        paleta: paleta(NOCHE, "rgba(56,189,248,0.35)", "rgba(14,58,82,0.7)", "rgba(99,102,241,0.25)"),
        acento: "#38bdf8",
        auto: false,
        contenido: (
          <Pantalla rotulo={`Tu ${t.anio} en vuelo`} acento="#38bdf8">
            <Titular lineas={["Todavía", "no hay vuelos", `en ${t.anio}`]} className="text-[13cqw]" acento="#38bdf8" pintadas={[2]} />
            <Aparece retraso={0.5}>
              <p className={FRASE}>Cuando cargues el primero, acá vas a ver cómo se te fue el año.</p>
            </Aparece>
          </Pantalla>
        ),
      },
    ];
  }

  const h: Historia[] = [];
  const codigos = t.mapa.puntos.map((p) => p.codigo);

  // 1. Portada: el año, enorme, y la cinta con tus aeródromos -----------------
  const acP = "#38bdf8";
  h.push({
    id: "portada",
    paleta: paleta(NOCHE, "rgba(56,189,248,0.55)", "rgba(37,99,235,0.45)", "rgba(165,228,255,0.25)"),
    acento: acP,
    auto: true,
    contenido: (
      <div className="relative flex flex-col h-full pt-[24cqw] pb-[10cqw]">
        <div className="px-[8cqw]">
          <Aparece>
            <Rotulo color={acP}>Vector · resumen del año</Rotulo>
          </Aparece>
        </div>
        <div className="flex-1 min-h-0 flex flex-col justify-center gap-[7cqw]">
          <div className="px-[8cqw]">
            <Titular lineas={["Tu", String(t.anio), "en vuelo"]} className="text-[24cqw] leading-[0.86]" acento={acP} pintadas={[1]} retraso={0.15} />
          </div>
          {codigos.length > 0 && (
            <Aparece retraso={0.9}>
              <Cinta textos={codigos} acento={acP} />
            </Aparece>
          )}
          <div className="px-[8cqw]">
            <Aparece retraso={1.2}>
              <p className="font-mono text-[3.1cqw] uppercase tracking-[0.16em] text-white/55">Tocá para avanzar · mantené para frenar</p>
            </Aparece>
          </div>
        </div>
        {anios.length > 1 && (
          <div data-no-tap className="px-[8cqw] flex flex-wrap gap-2">
            {anios.map((a) => (
              <Link
                key={a}
                href={`/dashboard/summary/tu-ano?anio=${a}`}
                aria-current={a === t.anio ? "page" : undefined}
                className={`inline-flex items-center min-h-11 px-4 rounded-full font-mono text-[13px] font-semibold border backdrop-blur-md ${
                  a === t.anio ? "bg-aviation-cyan text-noche border-aviation-cyan" : "border-white/20 bg-white/5 text-white/80"
                }`}
              >
                {a}
              </Link>
            ))}
          </div>
        )}
      </div>
    ),
  });

  // 2. Horas: el número como en la imagen exportada ----------------------------
  const acH = "#38bdf8";
  h.push({
    id: "horas",
    paleta: paleta("#06121c", "rgba(56,189,248,0.5)", "rgba(12,74,110,0.8)", "rgba(14,165,233,0.3)"),
    acento: acH,
    auto: true,
    contenido: (
      <Pantalla rotulo="Horas en el aire" acento={acH}>
        <Titular lineas={["Este año", "estuviste"]} className="text-[11cqw] text-white/80" />
        <Cifra valor={t.horas} decimales={1} acento={acH} unidad="hs" tam="38cqw" retraso={0.4} />
        <Titular lineas={["en el aire."]} className="text-[11cqw]" acento={acH} pintadas={[0]} retraso={0.7} />
        <Aparece retraso={1.2}>
          <p className={FRASE}>
            {t.horas >= 24
              ? `${formatearNumero(t.horas / 24, 1)} días enteros sin bajarte del avión.`
              : `${formatearNumero(Math.round(t.horas * 60))} minutos de cielo.`}
          </p>
        </Aparece>
      </Pantalla>
    ),
  });

  // 3. Vuelos, aterrizajes y días: la grilla de la imagen exportada ------------
  const acV = "#a5b4fc";
  h.push({
    id: "vuelos",
    paleta: paleta("#0c0a24", "rgba(129,140,248,0.55)", "rgba(49,46,129,0.8)", "rgba(196,181,253,0.3)"),
    acento: acV,
    auto: true,
    contenido: (
      <Pantalla rotulo="Vuelos y aterrizajes" acento={acV}>
        <Cifra valor={t.vuelos} acento={acV} unidad={t.vuelos === 1 ? "vuelo" : "vuelos"} tam="34cqw" />
        <div className="grid grid-cols-2 gap-x-[6cqw] gap-y-[4cqw]">
          <Dato rotulo="Aterrizajes" valor={t.aterrizajes} retraso={0.6} />
          <Dato rotulo="Días volando" valor={t.dias} retraso={0.75} />
        </div>
        <Aparece retraso={1.1}>
          <p className={FRASE}>
            {t.aterrizajes > t.vuelos
              ? `${formatearNumero(t.aterrizajes)} aterrizajes en ${formatearNumero(t.vuelos)} ${t.vuelos === 1 ? "vuelo" : "vuelos"}: algún circuito hubo.`
              : `${formatearNumero(t.aterrizajes)} ${t.aterrizajes === 1 ? "aterrizaje" : "aterrizajes"} anotados en el año.`}
          </p>
        </Aparece>
      </Pantalla>
    ),
  });

  // 4. Aeródromos: cuántos y el mapa -------------------------------------------
  if (t.aerodromos > 0) {
    const acA = "#5eead4";
    h.push({
      id: "aerodromos",
      paleta: paleta("#03181a", "rgba(45,212,191,0.45)", "rgba(15,79,74,0.85)", "rgba(94,234,212,0.25)"),
      acento: acA,
      auto: true,
      contenido: (
        <Pantalla rotulo="Aeródromos" acento={acA}>
          <div className="flex items-baseline gap-[3cqw]">
            <Cifra valor={t.aerodromos} acento={acA} tam="30cqw" />
            <Titular lineas={[t.aerodromos === 1 ? "lugar" : "lugares"]} className="text-[9cqw] text-white/80" retraso={0.5} />
          </div>
          {t.mapa.puntos.length > 0 && <MapaDePuntos mapa={t.mapa} base={t.base?.codigo ?? null} acento={acA} />}
          {t.base && (
            <Aparece retraso={1.1}>
              <p className={FRASE}>
                Tu base: <span className="text-white">{t.base.nombre}</span> <span className="font-mono text-[4.4cqw]" style={{ color: acA }}>{t.base.codigo}</span>
              </p>
            </Aparece>
          )}
        </Pantalla>
      ),
    });
  }

  // 4 bis. Tu top de aeródromos, como el top de canciones ----------------------
  if (t.mapa.puntos.length >= 3) {
    const acT = "#fda4af";
    const top = t.mapa.puntos.slice(0, 5);
    const max = top[0].visitas || 1;
    h.push({
      id: "top-aerodromos",
      paleta: paleta("#1c0710", "rgba(244,63,94,0.45)", "rgba(136,19,55,0.8)", "rgba(253,164,175,0.25)"),
      acento: acT,
      auto: true,
      contenido: (
        <Pantalla rotulo="Tu top 5" acento={acT} pie={<p className="text-[3.3cqw] text-white/55">Cuántas veces aparece cada uno en las rutas que escribiste.</p>}>
          <Titular lineas={["Los que más", "pisaste"]} className="text-[13cqw]" acento={acT} pintadas={[1]} />
          <Ranking
            acento={acT}
            filas={top.map((p) => ({
              titulo: p.codigo,
              detalle: p.nombre,
              valor: `${formatearNumero(p.visitas)}×`,
              proporcion: p.visitas / max,
            }))}
          />
        </Pantalla>
      ),
    });
  }

  // 5. Distancia ---------------------------------------------------------------
  if (t.distanciaNm > 0) {
    const acD = "#fdba74";
    const vueltas = t.distanciaNm / VUELTA_AL_MUNDO_NM;
    h.push({
      id: "distancia",
      paleta: paleta("#1c0a03", "rgba(251,146,60,0.55)", "rgba(154,52,18,0.8)", "rgba(253,186,116,0.3)"),
      acento: acD,
      auto: true,
      contenido: (
        <Pantalla rotulo="Distancia recorrida" acento={acD} pie={<p className="text-[3.3cqw] text-white/55">Aproximada: suma los tramos de la ruta que escribiste, sin desvíos ni circuitos.</p>}>
          <Cifra valor={t.distanciaNm} acento={acD} unidad="NM" tam="27cqw" />
          {/* Una vuelta al mundo por el ecuador, como una barra que se llena. */}
          <Aparece retraso={0.7}>
            <div className="h-[2.4cqw] rounded-full bg-white/10 overflow-hidden">
              <div className="h-full rounded-full" style={{ width: `${Math.min(100, Math.max(3, (vueltas % 1 || 1) * 100))}%`, background: `linear-gradient(90deg, ${acD}, #fff)` }} />
            </div>
            <p className="font-mono text-[3cqw] uppercase tracking-[0.16em] text-white/55 mt-[2cqw]">Una vuelta al mundo por el ecuador = 21.600 NM</p>
          </Aparece>
          <Aparece retraso={1}>
            <p className={FRASE}>
              {vueltas >= 1
                ? `Eso es ${formatearNumero(vueltas, 1)} vueltas al mundo.`
                : `Eso es el ${formatearNumero(Math.max(1, Math.round(vueltas * 100)))}% de una vuelta al mundo.`}
            </p>
          </Aparece>
        </Pantalla>
      ),
    });
  }

  // 6. El vuelo más largo ------------------------------------------------------
  if (t.masLargo) {
    const acL = "#f9a8d4";
    const [desde, ...resto] = t.masLargo.ruta.split(" → ");
    const hasta = resto.at(-1) ?? desde;
    h.push({
      id: "largo",
      paleta: paleta("#1a0512", "rgba(236,72,153,0.5)", "rgba(131,24,67,0.85)", "rgba(249,168,212,0.3)"),
      acento: acL,
      auto: true,
      contenido: (
        <Pantalla rotulo="Tu vuelo más largo" acento={acL}>
          <Cifra valor={t.masLargo.horas} decimales={1} acento={acL} unidad="hs" tam="34cqw" />
          {!t.masLargo.local && desde !== hasta ? (
            <ArcoDeRuta desde={desde} hasta={hasta} acento={acL} />
          ) : (
            <Titular lineas={[`Local en ${t.masLargo.ruta}`]} className="text-[9cqw]" />
          )}
          <Aparece retraso={1.2}>
            <p className={FRASE}>
              {t.masLargo.fecha ? `El ${t.masLargo.fecha}.` : ""} {t.masLargo.local ? "Sin salir de la zona del aeródromo." : "El que más tiempo te tuvo en el aire."}
            </p>
          </Aparece>
        </Pantalla>
      ),
    });
  }

  // 7. Tu mes ------------------------------------------------------------------
  if (t.mesTop) {
    const acM = "#bef264";
    const pct = Math.round((t.mesTop.horas / t.horas) * 100);
    h.push({
      id: "mes",
      paleta: paleta("#0b1503", "rgba(163,230,53,0.45)", "rgba(54,83,20,0.85)", "rgba(190,242,100,0.25)"),
      acento: acM,
      auto: true,
      contenido: (
        <Pantalla rotulo="Tu mes" acento={acM}>
          <Titular lineas={[mayuscula(t.mesTop.nombre)]} className="text-[22cqw]" acento={acM} pintadas={[0]} />
          <BarrasPorMes horasPorMes={t.horasPorMes} acento={acM} />
          <Aparece retraso={1.2}>
            <p className={FRASE}>
              {horasTxt(t.mesTop.horas)} h en {t.mesTop.nombre}: el {pct}% de tu año.
            </p>
          </Aparece>
        </Pantalla>
      ),
    });
  }

  // 8. Tu horario --------------------------------------------------------------
  if (t.momento) {
    const acE = "#67e8f9";
    const Icono = t.momento.nombre.includes("madrugada") ? Moon : t.momento.nombre.includes("mañana") ? Sunrise : t.momento.nombre.includes("atardecer") ? Sunset : Sun;
    h.push({
      id: "estilo",
      paleta: paleta("#041419", "rgba(34,211,238,0.45)", "rgba(22,78,99,0.85)", "rgba(250,204,21,0.18)"),
      acento: acE,
      auto: true,
      contenido: (
        <Pantalla rotulo="Tu horario" acento={acE}>
          <Aparece retraso={0.1}>
            <Icono className="w-[22cqw] h-[22cqw]" strokeWidth={1.4} style={{ color: acE }} aria-hidden="true" />
          </Aparece>
          <Titular lineas={["Volás", "sobre todo", t.momento.nombre]} className="text-[13cqw]" acento={acE} pintadas={[2]} retraso={0.3} />
          <Aparece retraso={1}>
            <p className={FRASE}>
              {horasTxt(t.momento.horas)} h entre las {t.momento.rango}, hora argentina.
            </p>
          </Aparece>
        </Pantalla>
      ),
    });
  }

  // 9. Tus aviones: los más volados, con matrícula (Federico, 2026-11-15) -----
  if (t.aviones.length) {
    const acA = "#fde047";
    const max = t.aviones[0].horas || 1;
    h.push({
      id: "aviones",
      paleta: paleta("#141103", "rgba(250,204,21,0.4)", "rgba(63,58,11,0.9)", "rgba(253,224,71,0.2)"),
      acento: acA,
      auto: true,
      contenido: (
        <Pantalla rotulo={t.aviones.length === 1 ? "Tu avión del año" : "Tus aviones del año"} acento={acA}>
          <Titular lineas={t.aviones.length === 1 ? ["Tu", "compañero"] : ["Tu", "hangar"]} className="text-[15cqw]" acento={acA} pintadas={[1]} />
          <Ranking
            acento={acA}
            filas={t.aviones.map((a) => ({
              titulo: a.matricula,
              detalle: `${a.tipo} · ${a.vuelos} ${a.vuelos === 1 ? "vuelo" : "vuelos"}`,
              valor: `${horasTxt(a.horas)} h`,
              proporcion: a.horas / max,
            }))}
          />
        </Pantalla>
      ),
    });
  }

  // 10. Noche e instrumentos ---------------------------------------------------
  if (t.nocheHoras > 0 || t.ifrHoras > 0) {
    const acN = "#c4b5fd";
    h.push({
      id: "noche",
      paleta: paleta("#05031a", "rgba(139,92,246,0.45)", "rgba(30,27,75,0.9)", "rgba(196,181,253,0.25)"),
      acento: acN,
      auto: true,
      contenido: (
        <Pantalla rotulo={t.nocheHoras > 0 && t.ifrHoras > 0 ? "Noche e instrumentos" : t.nocheHoras > 0 ? "Vuelo nocturno" : "Instrumentos"} acento={acN}>
          {t.nocheHoras > 0 && (
            <div>
              <p className="font-mono text-[3.2cqw] uppercase tracking-[0.16em] mb-[1cqw]" style={{ color: acN }}>De noche</p>
              <Cifra valor={t.nocheHoras} decimales={1} acento={acN} unidad="hs" tam="24cqw" />
            </div>
          )}
          {t.ifrHoras > 0 && (
            <div>
              <p className="font-mono text-[3.2cqw] uppercase tracking-[0.16em] mb-[1cqw]" style={{ color: acN }}>Por instrumentos (IMC)</p>
              <Cifra valor={t.ifrHoras} decimales={1} acento={acN} unidad="hs" tam="24cqw" retraso={0.5} />
            </div>
          )}
          <Aparece retraso={1}>
            <p className={FRASE}>
              {t.nocheHoras > 0 && `${Math.round((t.nocheHoras / t.horas) * 100)}% de tus horas fueron de noche.`}{" "}
              {t.ifrHoras > 0 && `${Math.round((t.ifrHoras / t.horas) * 100)}% fueron en instrumentos.`}
            </p>
          </Aparece>
        </Pantalla>
      ),
    });
  }

  // 11. Hitos ------------------------------------------------------------------
  if (t.hitos.horas || t.hitos.ppa) {
    const acT = "#fde047";
    h.push({
      id: "hitos",
      paleta: paleta("#170f02", "rgba(234,179,8,0.5)", "rgba(133,77,14,0.85)", "rgba(253,224,71,0.3)"),
      acento: acT,
      auto: true,
      contenido: (
        <Pantalla rotulo="Hitos del año" acento={acT}>
          {t.hitos.horas && (
            <div>
              <Titular lineas={["Pasaste las"]} className="text-[9cqw] text-white/80" />
              <Cifra valor={t.hitos.horas} acento={acT} tam="32cqw" />
              <Titular lineas={["horas de vuelo"]} className="text-[9cqw]" acento={acT} pintadas={[0]} retraso={0.5} />
            </div>
          )}
          {t.hitos.ppa && (
            <Aparece retraso={0.9}>
              <p className="font-display font-extrabold text-[12cqw] leading-[0.95] tracking-[-0.05em] text-white text-balance">Rendiste la PPA</p>
              <p className={`${FRASE} mt-[2cqw]`}>El {t.hitos.ppa.fecha}. De ahí en más, el cielo es tuyo.</p>
            </Aparece>
          )}
        </Pantalla>
      ),
    });
  }

  // 12. Contra el año anterior: dos barras -------------------------------------
  if (t.comparacion) {
    const acC = "#6ee7b7";
    const c = t.comparacion;
    const max = Math.max(t.horas, c.horasAnterior, 0.1);
    h.push({
      id: "comparacion",
      paleta: paleta("#03140f", "rgba(16,185,129,0.45)", "rgba(6,95,70,0.85)", "rgba(110,231,183,0.25)"),
      acento: acC,
      auto: true,
      contenido: (
        <Pantalla rotulo={`Contra ${c.anioAnterior}`} acento={acC}>
          {c.porcentaje === 0 ? (
            <Titular lineas={["Igual que", `en ${c.anioAnterior}`]} className="text-[17cqw]" />
          ) : (
            <div className="flex items-baseline">
              <span className={`${NUMERO} text-[30cqw] text-white`}>{c.porcentaje > 0 ? "+" : "−"}</span>
              <Contador valor={Math.abs(c.porcentaje)} className={`${NUMERO} text-[30cqw] text-white`} />
              <span className="font-display font-extrabold text-[14cqw] tracking-[-0.04em]" style={{ color: acC }}>%</span>
            </div>
          )}
          <Ranking
            acento={acC}
            filas={[
              { titulo: String(t.anio), detalle: "este año", valor: `${horasTxt(t.horas)} h`, proporcion: t.horas / max },
              { titulo: String(c.anioAnterior), detalle: "el anterior", valor: `${horasTxt(c.horasAnterior)} h`, proporcion: c.horasAnterior / max },
            ]}
          />
          <Aparece retraso={1}>
            <p className={FRASE}>{c.porcentaje > 0 ? "Más cielo que el año pasado." : c.porcentaje < 0 ? "Un año más tranquilo; el cielo espera." : "Constancia de piloto."}</p>
          </Aparece>
        </Pantalla>
      ),
    });
  }

  // 13. Cierre: la imagen para compartir -----------------------------------------
  const acF = "#38bdf8";
  h.push({
    id: "cierre",
    paleta: paleta(NOCHE, "rgba(56,189,248,0.4)", "rgba(12,26,38,0.9)", "rgba(251,146,60,0.22)"),
    acento: acF,
    auto: false,
    contenido: (
      <div className="relative flex flex-col h-full px-[7cqw] pt-[22cqw] pb-[6cqw] gap-[3cqw]">
        <div>
          <Aparece>
            <Rotulo color={acF}>Para compartir</Rotulo>
          </Aparece>
          <Titular lineas={[`Tu ${t.anio}, en una imagen`]} className="text-[9.5cqw] mt-[1.5cqw]" />
          <Aparece retraso={0.4}>
            <p className="text-[3.6cqw] text-white/65 mt-[1.5cqw]">Mandala al grupo del aeroclub o subila a tus historias: ya viene con lugar para la barra de arriba y la de abajo.</p>
          </Aparece>
        </div>
        <ExportarImagen anio={t.anio} acento={acF} />
        <p className="text-center text-[3cqw] text-white/45">Lleva las matrículas de tus aviones, no tu nombre.</p>
      </div>
    ),
  });

  return h;
}
