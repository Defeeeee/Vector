/**
 * La altura del sol sobre el horizonte, en grados, para un instante (UTC) y un lugar.
 *
 * Fórmulas de baja precisión del Almanaque Náutico (las de la NOAA simplificadas): el error es de
 * unas centésimas de grado, minutos en la hora de la puesta. Alcanza para lo que se usa: saber si
 * un vuelo leído como nocturno tenía el sol arriba (`importar-libro.ts`, `corregirLectura`).
 */
const rad = (g: number) => (g * Math.PI) / 180;
const grados = (r: number) => (r * 180) / Math.PI;

export function alturaDelSol(instante: Date, lat: number, lon: number): number {
  const n = instante.getTime() / 86_400_000 + 2440587.5 - 2451545.0; // días desde J2000
  const L = (280.46 + 0.9856474 * n) % 360;
  const g = rad((357.528 + 0.9856003 * n) % 360);
  const lambda = rad(L + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g));
  const eps = rad(23.439 - 0.0000004 * n);
  const dec = Math.asin(Math.sin(eps) * Math.sin(lambda));
  const ar = Math.atan2(Math.cos(eps) * Math.sin(lambda), Math.cos(lambda));
  const tsl = rad((280.46061837 + 360.98564736629 * n + lon) % 360); // tiempo sidéreo local
  const h = tsl - ar;
  return grados(Math.asin(Math.sin(rad(lat)) * Math.sin(dec) + Math.cos(rad(lat)) * Math.cos(dec) * Math.cos(h)));
}

const MIN_MS = 60_000;
/** El borde de arriba del disco en el horizonte, con la refracción: la salida y la puesta. */
const HORIZONTE = -0.833;
/** El fin del crepúsculo civil: ahí empieza la noche (RAAC 61.001, "Noche"). */
const CREPUSCULO_CIVIL = -6;

export interface SolDelDia {
  /** ms desde epoch; `null` si ese día el sol no cruza esa altura (cerca del polo). */
  inicioCrepusculo: number | null;
  salida: number | null;
  puesta: number | null;
  finCrepusculo: number | null;
}

/** La salida, la puesta y el crepúsculo civil del día (solar) que contiene a `instante` en ese lugar. */
export function solDelDia(instante: Date, lat: number, lon: number): SolDelDia {
  const dia = 24 * 3600_000;
  // El mediodía solar medio más cercano: de ahí para atrás el sol sube, para adelante baja.
  const corrido = (-lon / 15 + 12) * 3600_000;
  const mediodia = Math.round((instante.getTime() - corrido) / dia) * dia + corrido;
  const cruce = (otro: number, altura: number): number | null => {
    let arriba = mediodia, abajo = otro;
    if (alturaDelSol(new Date(arriba), lat, lon) < altura || alturaDelSol(new Date(abajo), lat, lon) > altura) return null;
    while (Math.abs(arriba - abajo) > MIN_MS / 4) {
      const m = (arriba + abajo) / 2;
      if (alturaDelSol(new Date(m), lat, lon) >= altura) arriba = m;
      else abajo = m;
    }
    return Math.round(arriba / MIN_MS) * MIN_MS;
  };
  return {
    inicioCrepusculo: cruce(mediodia - dia / 2, CREPUSCULO_CIVIL),
    salida: cruce(mediodia - dia / 2, HORIZONTE),
    puesta: cruce(mediodia + dia / 2, HORIZONTE),
    finCrepusculo: cruce(mediodia + dia / 2, CREPUSCULO_CIVIL),
  };
}

/** ¿Es de noche ahí? Entre el fin del crepúsculo civil de la tarde y el comienzo del de la mañana. */
export function esDeNoche(instante: Date, lat: number, lon: number): boolean {
  return alturaDelSol(instante, lat, lon) < CREPUSCULO_CIVIL;
}
