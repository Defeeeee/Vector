import type { Flight } from "@/types";

/**
 * Qué horas de las columnas de piloto son **de piloto al mando**.
 *
 * El libro tiene una sola tanda de columnas de piloto (día y noche, local y travesía), y
 * ahí se anotan también los vuelos con instructor a bordo: la instrucción, la adaptación
 * a un avión nuevo y la readaptación. Esas horas son de vuelo, pero **no de piloto al
 * mando**: la RAAC 61.120(c)(2)(i) deja anotar como PIC al piloto privado o comercial sólo
 * el tiempo en que es el único que manipula los mandos de un avión para el que está
 * habilitado, o el único ocupante. Con un instructor que corrige, ninguna de las dos.
 *
 * Lo que distingue a esos vuelos es la finalidad (`purpose`, las siglas del libro y del
 * CAD). El examen (EXA) sigue contando: el que vuela es el postulante.
 *
 * Las horas nocturnas de la PCA no pasan por acá: la 61.620(a)(1)(iv) pide horas de vuelo
 * nocturno, y las de instrucción lo son (ver `EXTRACTORES` en `pca-progress.ts`).
 *
 * Las horas de apertura (`opening_pic_*`) no se pueden separar —llegan sin finalidad— y
 * siguen contando como las cargó el piloto.
 */
export const FINALIDADES_CON_INSTRUCTOR = ["INST", "ADAP", "READ"] as const;

export function esConInstructor(f: Pick<Flight, "purpose">): boolean {
  const p = (f.purpose || "").trim().toUpperCase();
  return (FINALIDADES_CON_INSTRUCTOR as readonly string[]).includes(p);
}

const n = (v: number | undefined | null) => Number(v) || 0;

/** Las horas de piloto al mando del vuelo: las de las columnas de piloto, salvo con instructor. */
export function horasAlMando(f: Flight): { total: number; travesia: number } {
  if (esConInstructor(f)) return { total: 0, travesia: 0 };
  return {
    total: n(f.pic_day_loc) + n(f.pic_day_tra) + n(f.pic_night_loc) + n(f.pic_night_tra),
    travesia: n(f.pic_day_tra) + n(f.pic_night_tra),
  };
}
