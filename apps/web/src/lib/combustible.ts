/**
 * El combustible mínimo para salir en VFR (3.57.0), según la RAAC 91.151(a), IV edición:
 *
 * > (1) VFR diurno: volar al aeródromo de aterrizaje previsto y, después, disponer de una reserva
 * > de combustible final durante por lo menos 30 minutos a altitud normal de crucero; (2) VFR
 * > nocturno: … por lo menos 45 minutos …
 *
 * La norma pide además tener en cuenta la meteorología y todo retraso previsto: eso no se calcula
 * acá, y la pantalla lo dice. Es el mínimo, no lo recomendable.
 */

export const RESERVA_VFR_DIURNO_MIN = 30;
export const RESERVA_VFR_NOCTURNO_MIN = 45;

export interface CombustibleVfr {
  /** Lo que se quema en el vuelo, sin viento ni rodaje (L). */
  vueloL: number;
  reservaMin: number;
  reservaL: number;
  /** Vuelo más reserva, redondeado para arriba (L). */
  minimoL: number;
}

export function combustibleVfr({ minutosVuelo, consumoLh, noche }: { minutosVuelo: number; consumoLh: number; noche: boolean }): CombustibleVfr | null {
  if (!(minutosVuelo > 0) || !(consumoLh > 0)) return null;
  const reservaMin = noche ? RESERVA_VFR_NOCTURNO_MIN : RESERVA_VFR_DIURNO_MIN;
  const vueloL = (minutosVuelo / 60) * consumoLh;
  const reservaL = (reservaMin / 60) * consumoLh;
  return { vueloL, reservaMin, reservaL, minimoL: Math.ceil(vueloL + reservaL) };
}

/** El consumo de cada tramo (L), a la TAS y el consumo del avión, sin viento. */
export function litrosPorTramo(distanciasNm: number[], tasKt: number, consumoLh: number): number[] {
  if (!(tasKt > 0) || !(consumoLh > 0)) return distanciasNm.map(() => 0);
  return distanciasNm.map((d) => (d / tasKt) * consumoLh);
}
