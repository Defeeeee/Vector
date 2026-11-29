/**
 * Los cronómetros de la pantalla de vuelo (3.55.0): el tiempo de vuelo desde "Volar", un cronómetro
 * de tramo que el piloto arranca y reinicia, y el tiempo desde el último cambio de tanque. Se guardan
 * en el teléfono con la hora en que arrancaron (no un contador): si iOS cierra la app en vuelo, al
 * volver siguen bien.
 */

export interface Cronometros {
  /** Cuándo arrancó el cronómetro del tramo (ms), o null si está parado. */
  tramoDesde: number | null;
  /** Cuándo se cambió de tanque por última vez (ms), o null si no se marcó. */
  tanqueDesde: number | null;
}

export const CLAVE_CRONOMETROS = "vector-cronometros";
export const SIN_CRONOMETROS: Cronometros = { tramoDesde: null, tanqueDesde: null };

/** Lo guardado, o nada si no se entiende o es de hace más de 12 h (otro día de vuelo). */
export function leerCronometros(texto: string | null, ahora: number): Cronometros {
  try {
    const x = JSON.parse(texto ?? "") as Partial<Cronometros>;
    const vale = (n: unknown) => (typeof n === "number" && Number.isFinite(n) && n <= ahora && ahora - n < 12 * 3_600_000 ? n : null);
    return { tramoDesde: vale(x.tramoDesde), tanqueDesde: vale(x.tanqueDesde) };
  } catch {
    return SIN_CRONOMETROS;
  }
}

/** "4:05" hasta una hora, "1:04:05" desde ahí. Nunca negativo. */
export function reloj(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const seg = String(s % 60).padStart(2, "0");
  return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${seg}` : `${m}:${seg}`;
}

/**
 * Cuánto hay que mover el centro del mapa (en píxeles del mapa, sin rotar) para que el avión quede
 * `dx` px a la derecha y `dy` px abajo del centro de la pantalla, con el mapa rotado `grados` en el
 * sentido del reloj (la pantalla de vuelo con la nariz arriba). El centro va a avión − este vector.
 */
export function corrimientoRotado(dx: number, dy: number, grados: number): { x: number; y: number } {
  const t = (grados * Math.PI) / 180;
  return { x: dx * Math.cos(t) + dy * Math.sin(t), y: -dx * Math.sin(t) + dy * Math.cos(t) };
}
