import type { Flight, Transaction } from "@/types";

/**
 * Cuánto salió cada vuelo.
 *
 * Para un alumno de escuela que paga la hora, ésta es la información que más
 * mira, y hasta ahora Vector la tenía toda y no la mostraba nunca: el precio vive
 * en `aircraft.cost_per_hour`, el cobro vive en `transactions`, y la bitácora no
 * decía ni una palabra.
 *
 * **El número sale de la transacción, no de una cuenta.** Es la decisión de diseño
 * de este módulo y no es un detalle: `_sync_flight_transaction` en el backend
 * calcula `duration × cost_per_hour − descuento` **en el momento de cargar el
 * vuelo** y guarda el resultado. Recalcularlo acá con el `cost_per_hour` de hoy
 * mostraría el precio actual en un vuelo de hace seis meses — y en una escuela el
 * precio de la hora sube. La transacción es el precio histórico; la cuenta es una
 * suposición.
 *
 * **Sólo hay costo en modo `balance`.** En modo `packs` el vuelo consume horas de
 * un pack y el backend borra la transacción a propósito, así que no hay pesos que
 * mostrar. La pregunta equivalente ahí —cuántas horas te quedan— ya la contesta
 * `FlightPackWidget`.
 */

/**
 * Lo cobrado por cada vuelo, indexado por `flight_id`.
 *
 * Un mapa y no una búsqueda por vuelo: la bitácora dibuja decenas de filas y
 * recorrer todas las transacciones en cada una es cuadrático sin necesidad.
 */
export function costosPorVuelo(transactions: Transaction[]): Map<string, number> {
  const mapa = new Map<string, number>();
  for (const tx of transactions) {
    if (tx.type !== "charge" || !tx.flight_id) continue;
    // Los cobros se guardan en negativo (`amount: -net_cost`), porque el saldo es
    // la suma de todas las transacciones. Lo que salió el vuelo es su magnitud.
    mapa.set(tx.flight_id, (mapa.get(tx.flight_id) ?? 0) + Math.abs(tx.amount));
  }
  return mapa;
}

/**
 * Lo que salió un vuelo, o `null` si no hay nada confiable que mostrar.
 *
 * **Cero se trata como "no sé", no como "gratis".** Un cobro en cero sale de dos
 * situaciones que desde acá son indistinguibles: la aeronave no tiene precio
 * cargado —de las seis de Federico, cuatro están en 0— o el vuelo tuvo un
 * descuento del 100%. La primera es mucho más común, y escribir "$ 0" sobre un
 * vuelo que el piloto pagó es peor que no escribir nada.
 */
export function costoDeVuelo(flight: Flight, costos: Map<string, number>): number | null {
  const monto = costos.get(flight.id);
  return monto ? monto : null;
}

export interface GastoDelPeriodo {
  pesos: number;
  /** Cuántos vuelos aportaron al total. Los que no tienen costo no cuentan. */
  vuelos: number;
  horas: number;
}

/**
 * Lo gastado en un mes, por la **fecha del vuelo** y no la de la transacción.
 *
 * Importa: `transactions.created_at` es cuándo se cargó el vuelo, no cuándo se
 * voló. Un vuelo de julio anotado en agosto —que es lo que pasa cuando alguien se
 * pone al día con la bitácora— caería en el mes equivocado y haría que "este mes"
 * mienta en los dos meses a la vez.
 *
 * `mes` es "YYYY-MM"; se compara por prefijo de texto, sin construir un `Date`.
 */
export function gastoDelMes(
  flights: Flight[],
  costos: Map<string, number>,
  mes: string
): GastoDelPeriodo {
  let pesos = 0;
  let vuelos = 0;
  let horas = 0;
  for (const f of flights) {
    if (!f.date?.startsWith(mes)) continue;
    const monto = costos.get(f.id);
    if (!monto) continue;
    pesos += monto;
    horas += f.duration || 0;
    vuelos += 1;
  }
  return { pesos, vuelos, horas };
}

/**
 * Un importe escrito a mano: "185.000", "$ 185000", "1.500,50".
 *
 * `null` es vacío y `undefined` es que no se entiende. **"185.000" son ciento ochenta y cinco
 * mil**: un `<input type="number">` lo tomaría como 185, y por eso los campos son de texto.
 */
export function leerPesos(texto: string | null | undefined): number | null | undefined {
  const t = (texto ?? "").replace(/[$\s]/g, "");
  if (!t) return null;
  let limpio: string;
  if (/^\d{1,3}(\.\d{3})+(,\d{1,2})?$/.test(t)) limpio = t.replace(/\./g, "").replace(",", ".");
  else if (/^\d+([.,]\d{1,2})?$/.test(t)) limpio = t.replace(",", ".");
  else return undefined;
  const n = Number(limpio);
  return n <= TOPE_IMPORTE ? n : undefined;
}

/** El mismo tope que el backend (`models/flight.py`). */
const TOPE_IMPORTE = 1e9;

/** Un importe guardado, como se escribe en el campo: 185000 → "185.000". */
export function importeEnCampo(n: number | null | undefined): string {
  if (n === null || n === undefined) return "";
  const [entero, decimal] = String(Math.round(n * 100) / 100).split(".");
  return entero.replace(/\B(?=(\d{3})+$)/g, ".") + (decimal ? `,${decimal.padEnd(2, "0")}` : "");
}

/**
 * Lo que se va a cobrar, para mostrarlo antes de guardar. Gemela de `cobro_del_vuelo`
 * (`apps/api/src/services/cobros.py`), que es la que cobra: horas por tarifa, menos el
 * descuento, más las tasas. La tarifa del vuelo le gana a la del avión, y 0 es una hora que no
 * se cobra.
 */
export function cobroDelVuelo(
  v: { horas: number; tarifa?: number | null; tasas?: number | null; descuento?: { tipo?: string | null; monto?: number | null } },
  costoDelAvion?: number | null,
): number {
  const bruto = (v.horas || 0) * (v.tarifa ?? costoDelAvion ?? 0);
  const monto = v.descuento?.monto || 0;
  const descuento = v.descuento?.tipo === "value" ? monto : v.descuento?.tipo === "percent" ? bruto * (monto / 100) : 0;
  return Math.max(0, bruto - descuento) + (v.tasas ?? 0);
}

/**
 * La tarifa y las tasas del formulario. Un campo que no vino no se manda: el backend no lo
 * toca. Uno vacío va en null: vuelve a la tarifa del avión, o a no tener tasas.
 */
export function cobroDelFormulario(fd: FormData): { error: string } | { campos: { tarifa_hora?: number | null; tasas?: number | null } } {
  const campos: { tarifa_hora?: number | null; tasas?: number | null } = {};
  for (const [nombre, que] of [["tarifa_hora", "La tarifa por hora no se entiende"], ["tasas", "Las tasas no se entienden"]] as const) {
    if (!fd.has(nombre)) continue;
    const n = leerPesos(String(fd.get(nombre) ?? ""));
    if (n === undefined) return { error: `${que}. Escribí el importe en pesos, por ejemplo 185.000.` };
    campos[nombre] = n;
  }
  return { campos };
}

/**
 * Pesos argentinos, sin centavos.
 *
 * Los centavos son ruido en cifras de seis y siete dígitos —la hora de un Cessna
 * en el aeroclub anda por los $185.000— y el separador de miles es lo único que
 * hace legible ese número de un vistazo.
 */
export function pesos(n: number): string {
  return `$ ${Math.round(n).toLocaleString("es-AR", { maximumFractionDigits: 0 })}`;
}

/** Lo cobrado por las horas: el cobro sin las tasas, que no son precio de la hora. */
function costoDeLasHoras(flight: Flight, costos: Map<string, number>): number {
  return Math.max(0, (costos.get(flight.id) ?? 0) - (flight.tasas ?? 0));
}

/**
 * El precio por hora que sale de un vuelo ya cobrado.
 *
 * Se deriva del cobro y la duración en vez de leer `aircraft.cost_per_hour`, por
 * el mismo motivo que todo lo demás en este módulo: éste es el precio que se pagó,
 * el otro es el que rige hoy. Devuelve `null` si el vuelo no tiene costo o dura
 * cero.
 */
export function precioPorHoraDe(flight: Flight, costos: Map<string, number>): number | null {
  const monto = costoDeLasHoras(flight, costos);
  if (!monto || !flight.duration) return null;
  return monto / flight.duration;
}

export interface PrecioMensual {
  /** "YYYY-MM". */
  mes: string;
  /** Promedio ponderado por horas de lo que salió la hora ese mes. */
  porHora: number;
  pesos: number;
  horas: number;
}

/**
 * Lo que costó la hora, mes a mes.
 *
 * Es una serie que ningún piloto tiene en ningún lado y que sale gratis de datos
 * que ya están: cada transacción guarda el precio **del día en que se voló**, así
 * que la serie muestra los aumentos reales de la escuela y no una proyección del
 * precio de hoy hacia atrás.
 *
 * **Ponderado por horas y no promedio de vuelos**: un vuelo de 0,3 h en el avión
 * caro no debería mover el mes tanto como uno de 3 h en el barato.
 *
 * Sólo devuelve los meses con cobros. Un mes sin datos no es un mes a $0, y meterlo
 * como cero hundiría la línea del gráfico hasta el piso.
 */
export function precioPorMes(flights: Flight[], costos: Map<string, number>): PrecioMensual[] {
  const acum = new Map<string, { pesos: number; horas: number }>();
  for (const f of flights) {
    const monto = costoDeLasHoras(f, costos);
    if (!monto || !f.date || !f.duration) continue;
    const mes = f.date.slice(0, 7);
    const a = acum.get(mes) ?? { pesos: 0, horas: 0 };
    a.pesos += monto;
    a.horas += f.duration;
    acum.set(mes, a);
  }
  return Array.from(acum.entries())
    .map(([mes, a]) => ({ mes, pesos: a.pesos, horas: a.horas, porHora: a.pesos / a.horas }))
    .sort((x, y) => x.mes.localeCompare(y.mes));
}
