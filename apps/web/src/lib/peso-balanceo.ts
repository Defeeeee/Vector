/**
 * Peso y balanceo (3.57.0): lo que el piloto copia del manual del avión (vacío, estaciones, máximos
 * y la envolvente del centro de gravedad) y la cuenta de cada vuelo, al despegue y al aterrizaje.
 *
 * Vector no trae datos de ningún avión: la envolvente y los brazos son del manual de **ese** avión
 * (cambian con cada pesada), y los carga el piloto. Las unidades son las del manual, sin convertir
 * nada salvo el combustible, que se carga en litros y se pasa a peso con la densidad de la AVGAS.
 * Es una ayuda para la cuenta: manda el manual del avión.
 */

export type UnidadPeso = "kg" | "lb";
export type UnidadBrazo = "m" | "cm" | "mm" | "in";

export interface Estacion {
  id: string;
  nombre: string;
  /** Distancia al datum, en la unidad del manual. */
  brazo: number;
  /** Lo máximo que admite (peso, o litros si es combustible). */
  max?: number | null;
  /** El combustible se carga en litros. */
  combustible?: boolean;
}

export interface PerfilPesoBalanceo {
  unidadPeso: UnidadPeso;
  unidadBrazo: UnidadBrazo;
  vacio: { peso: number; brazo: number };
  estaciones: Estacion[];
  maxDespegue: number;
  maxAterrizaje?: number | null;
  /** La envolvente del CG: los vértices en orden, cada uno [brazo, peso]. */
  envolvente: [number, number][];
}

/** Densidad de la AVGAS 100LL (kg/L), la que usan los manuales de los livianos. */
export const DENSIDAD_AVGAS = 0.72;
const KG_A_LB = 2.20462;

export function pesoDeCombustible(litros: number, unidad: UnidadPeso): number {
  const kg = litros * DENSIDAD_AVGAS;
  return unidad === "lb" ? kg * KG_A_LB : kg;
}

/** Un perfil vacío para empezar a cargar, con las estaciones de un liviano de escuela. */
export function perfilParaEmpezar(): PerfilPesoBalanceo {
  return {
    unidadPeso: "kg",
    unidadBrazo: "m",
    vacio: { peso: 0, brazo: 0 },
    estaciones: [
      { id: "delanteros", nombre: "Piloto y acompañante", brazo: 0 },
      { id: "equipaje", nombre: "Equipaje", brazo: 0 },
      { id: "combustible", nombre: "Combustible", brazo: 0, combustible: true },
    ],
    maxDespegue: 0,
    maxAterrizaje: null,
    envolvente: [],
  };
}

const numero = (x: unknown): number | null => (typeof x === "number" && Number.isFinite(x) ? x : null);

/** Lo guardado en el avión, limpio; null si no tiene la forma (o no hay nada). */
export function leerPerfil(x: unknown): PerfilPesoBalanceo | null {
  if (!x || typeof x !== "object") return null;
  const o = x as Record<string, unknown>;
  const vacio = o.vacio as Record<string, unknown> | undefined;
  const peso = numero(vacio?.peso), brazo = numero(vacio?.brazo), max = numero(o.maxDespegue);
  if (peso === null || brazo === null || max === null) return null;
  const estaciones = Array.isArray(o.estaciones)
    ? (o.estaciones as Record<string, unknown>[]).flatMap((e, i) => {
        const b = numero(e?.brazo);
        if (b === null) return [];
        return [{ id: typeof e.id === "string" && e.id ? e.id : `e${i}`, nombre: typeof e.nombre === "string" ? e.nombre : `Estación ${i + 1}`, brazo: b, max: numero(e.max), ...(e.combustible === true ? { combustible: true } : {}) }];
      })
    : [];
  const envolvente = Array.isArray(o.envolvente)
    ? (o.envolvente as unknown[]).flatMap((v) => (Array.isArray(v) && numero(v[0]) !== null && numero(v[1]) !== null ? [[v[0] as number, v[1] as number] as [number, number]] : []))
    : [];
  return {
    unidadPeso: o.unidadPeso === "lb" ? "lb" : "kg",
    unidadBrazo: o.unidadBrazo === "in" || o.unidadBrazo === "cm" || o.unidadBrazo === "mm" ? o.unidadBrazo : "m",
    vacio: { peso, brazo },
    estaciones,
    maxDespegue: max,
    maxAterrizaje: numero(o.maxAterrizaje),
    envolvente,
  };
}

/** Lo que falta para poder hacer la cuenta (vacío si está completo). */
export function faltaEnPerfil(p: PerfilPesoBalanceo): string[] {
  const falta: string[] = [];
  if (!(p.vacio.peso > 0)) falta.push("el peso vacío");
  if (!(p.vacio.brazo !== 0)) falta.push("el brazo del peso vacío");
  if (!(p.maxDespegue > 0)) falta.push("el peso máximo de despegue");
  if (!p.estaciones.length) falta.push("al menos una estación de carga");
  if (p.envolvente.length < 3) falta.push("la envolvente (tres puntos o más)");
  return falta;
}

/** ¿El punto [brazo, peso] está dentro del polígono (o sobre su borde)? */
export function dentroDeEnvolvente(poligono: [number, number][], punto: [number, number]): boolean {
  if (poligono.length < 3) return false;
  const [x, y] = punto;
  let dentro = false;
  for (let i = 0, j = poligono.length - 1; i < poligono.length; j = i++) {
    const [xi, yi] = poligono[i];
    const [xj, yj] = poligono[j];
    // Sobre el borde cuenta como adentro.
    const cruz = (x - xi) * (yj - yi) - (y - yi) * (xj - xi);
    const enRango = Math.min(xi, xj) - 1e-9 <= x && x <= Math.max(xi, xj) + 1e-9 && Math.min(yi, yj) - 1e-9 <= y && y <= Math.max(yi, yj) + 1e-9;
    if (Math.abs(cruz) < 1e-9 * Math.max(1, Math.abs(xj - xi) + Math.abs(yj - yi)) && enRango) return true;
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) dentro = !dentro;
  }
  return dentro;
}

export interface EstadoPB {
  peso: number;
  momento: number;
  /** El centro de gravedad: momento / peso, en la unidad de brazo. */
  cg: number;
  dentro: boolean;
  excedeMaximo: boolean;
}

export interface ResultadoPB {
  despegue: EstadoPB;
  aterrizaje: EstadoPB;
  /** Lo que no está bien, para decirlo arriba. */
  avisos: string[];
}

const fmt = (n: number) => (Math.round(n * 10) / 10).toLocaleString("es-AR");

/**
 * La cuenta. `cargas` tiene el peso de cada estación (en la unidad del manual) y, en la del
 * combustible, los litros. `quemadoL` es lo que se consume en el vuelo: el aterrizaje es el
 * despegue sin eso.
 */
export function calcularPesoBalanceo(p: PerfilPesoBalanceo, cargas: Record<string, number>, quemadoL = 0): ResultadoPB {
  const avisos: string[] = [];
  let peso = p.vacio.peso;
  let momento = p.vacio.peso * p.vacio.brazo;
  let brazoCombustible: number | null = null;
  let litros = 0;
  for (const e of p.estaciones) {
    const valor = Math.max(0, cargas[e.id] ?? 0);
    if (e.max != null && valor > e.max) avisos.push(`${e.nombre}: ${fmt(valor)} ${e.combustible ? "L" : p.unidadPeso}, más que el máximo de ${fmt(e.max)}.`);
    const w = e.combustible ? pesoDeCombustible(valor, p.unidadPeso) : valor;
    if (e.combustible) {
      brazoCombustible = e.brazo;
      litros += valor;
    }
    peso += w;
    momento += w * e.brazo;
  }
  const estado = (w: number, m: number, max: number | null | undefined): EstadoPB => {
    const cg = w > 0 ? m / w : 0;
    return { peso: w, momento: m, cg, dentro: dentroDeEnvolvente(p.envolvente, [cg, w]), excedeMaximo: max != null && max > 0 && w > max + 1e-9 };
  };
  const despegue = estado(peso, momento, p.maxDespegue);
  const quemado = Math.min(Math.max(0, quemadoL), litros);
  const wq = brazoCombustible !== null ? pesoDeCombustible(quemado, p.unidadPeso) : 0;
  const aterrizaje = estado(peso - wq, momento - wq * (brazoCombustible ?? 0), p.maxAterrizaje ?? p.maxDespegue);
  if (quemadoL > litros + 1e-9) avisos.push(`El vuelo quema ${fmt(quemadoL)} L y cargaste ${fmt(litros)} L.`);
  if (despegue.excedeMaximo) avisos.push(`Al despegue pesás ${fmt(despegue.peso)} ${p.unidadPeso}, más que el máximo de ${fmt(p.maxDespegue)}.`);
  if (!despegue.dentro) avisos.push("Al despegue el centro de gravedad queda fuera de la envolvente.");
  if (aterrizaje.excedeMaximo) avisos.push(`Al aterrizaje pesás ${fmt(aterrizaje.peso)} ${p.unidadPeso}, más que el máximo de aterrizaje.`);
  if (!aterrizaje.dentro) avisos.push("Al aterrizaje el centro de gravedad queda fuera de la envolvente.");
  return { despegue, aterrizaje, avisos };
}
