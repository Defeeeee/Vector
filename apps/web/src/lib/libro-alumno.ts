import type { Aircraft, HorasDeAlumno } from "@/types";
import { horasDeAlumno, horasDelVueloDeAlumno } from "@/lib/apertura-alumno";
import {
  RENGLONES_POR_HOJA,
  claseOficial,
  sumar,
  valoresEnCero,
  type HojaLibro,
  type RenglonLibro,
  type ValoresLibro,
} from "@/lib/libro-anac";

/**
 * Las horas de alumno piloto en el libro de un piloto (`logbooks.horas_alumno`, migración 064).
 *
 * Es lo que ANAC le indicó a Federico en ventanilla (2026-12-30) para que le cuenten las horas
 * del curso de PPA cuando el libro ya está foliado:
 *
 * - **Los vuelos van antes de todo**, en hojas propias con el encabezado de alumno piloto. Se
 *   numeran aparte (A1, A2…): correr la numeración desacomodaría los dorsos guardados y las hojas
 *   ya foliadas.
 * - **Las hojas foliadas no se corrigen**: sus totales quedan como estaban. En la última del
 *   libro, la que todavía falta foliar (`desde_hoja`), se testa la columna "Aeroaplicador", se le pone "Alumno piloto" y ahí se suman
 *   las horas, con la aclaración. Desde la siguiente se arrastran solas.
 * - **Doble comando y vuelo solo van sumados**, en esa única columna. En los datos quedan
 *   separados, y las navegaciones, que la planilla de la escuela no discrimina, aparte.
 * - **Suman al total general** (RAAC 61.120(e): se acredita por completo el tiempo solo y en
 *   instrucción con doble mando). Como esa zona de la hoja dice que no suma, la hoja lo aclara.
 *
 * No es una norma escrita: es un procedimiento indicado de palabra. Por eso el campo se carga a
 * pedido y no hay pantalla. Puro.
 */

type VueloDeAlumno = HorasDeAlumno["vuelos"][number];

/** Lo que va en la columna que en la hoja de siempre es "Aeroaplicador". */
const valores = (horas: number, aterrizajes = 0): ValoresLibro => ({ ...valoresEnCero(), aeroaplicador: horas, aterrizajes });

function renglon(v: VueloDeAlumno, aviones: Aircraft[]): RenglonLibro {
  const [, mes, dia] = v.fecha.split("-");
  const avion = aviones.find((a) => a.registration?.trim().toUpperCase() === v.matricula.trim().toUpperCase());
  return {
    dia: dia ?? "",
    mes: mes ?? "",
    // La planilla no trae horarios: en blanco. El lugar de los locales lo dijo el piloto.
    horaSalida: "",
    desde: v.desde ?? "",
    hasta: v.hasta ?? "",
    horaLlegada: "",
    finalidad: "INST",
    marcaModelo: (avion?.icao ?? "").trim().toUpperCase() || (avion?.type ?? ""),
    matricula: v.matricula,
    potencia: avion?.potencia_hp ? String(avion.potencia_hp) : "",
    clase: claseOficial(avion?.type_acft),
    certificante: null,
    valores: valores(horasDelVueloDeAlumno(v), v.aterrizajes ?? 0),
  };
}

/** Las hojas A1, A2…: por fecha, hoja nueva al cambiar el año, y la última cerrada. */
export function hojasDeAlumno(horas: HorasDeAlumno, aviones: Aircraft[], capacidad = RENGLONES_POR_HOJA): HojaLibro[] {
  // `sort` es estable: dos vuelos del mismo día quedan en el orden de la planilla.
  const vuelos = [...horas.vuelos].sort((a, b) => a.fecha.localeCompare(b.fecha));
  const hojas: HojaLibro[] = [];
  let actual: HojaLibro | null = null;
  for (const v of vuelos) {
    const anio = Number(v.fecha.slice(0, 4)) || 0;
    if (!actual || actual.anio !== anio || actual.renglones.length === capacidad) {
      const anterior: ValoresLibro = actual?.siguiente ?? valoresEnCero();
      actual = { anio, capacidad, cerrada: false, renglones: [], anterior, siguiente: anterior, alumno: "hoja" };
      hojas.push(actual);
    }
    const r = renglon(v, aviones);
    actual.renglones.push(r);
    actual.siguiente = sumar(actual.siguiente, r.valores);
  }
  // Después de la última viene el examen, en otra hoja: lo que sobra se tacha.
  for (const h of hojas) h.cerrada = h.renglones.length < h.capacidad;
  return hojas;
}

/**
 * El libro con las horas de alumno: las hojas propias adelante y las horas sumadas desde
 * `desde_hoja`, con sus aterrizajes (Federico, 2026-12-30).
 *
 * `null` si el libro tiene horas de aeroaplicador: la columna es una sola y no se mezclan.
 */
export function conHorasDeAlumno(hojas: HojaLibro[], horas: HorasDeAlumno | null | undefined, aviones: Aircraft[], capacidad = RENGLONES_POR_HOJA): HojaLibro[] | null {
  if (!horas?.vuelos.length) return hojas;
  if (hojas.some((h) => h.siguiente.aeroaplicador > 0)) return null;
  const total = valores(horasDeAlumno([{ horas_alumno: horas }]), aterrizajesDeAlumno(horas));
  // Un libro con menos hojas que las que había al cargarlo: en la última que haya.
  const ajuste = Math.min(Math.max(1, horas.desde_hoja), hojas.length) - 1;
  return [
    ...hojasDeAlumno(horas, aviones, capacidad),
    ...hojas.map((h, i): HojaLibro => {
      if (i < ajuste) return h;
      const siguiente = sumar(h.siguiente, total);
      return i === ajuste ? { ...h, siguiente, alumno: "ajuste" } : { ...h, anterior: sumar(h.anterior, total), siguiente, alumno: "sigue" };
    }),
  ];
}

const aterrizajesDeAlumno = (horas: HorasDeAlumno) => horas.vuelos.reduce((n, v) => n + (v.aterrizajes ?? 0), 0);

const dia = (iso: string) => iso.split("-").reverse().join("/");

/** La aclaración que va al pie de la hoja donde se suman. */
export function aclaracionDelAjuste(horas: HorasDeAlumno, hojasA: number): string {
  const fechas = horas.vuelos.map((v) => v.fecha).sort();
  const total = horasDeAlumno([{ horas_alumno: horas }]).toFixed(1).replace(".", ",");
  return (
    `ACLARACIÓN: columna AEROAPLICADOR testada; léase ALUMNO PILOTO. Se suman acá ${total} h y ${aterrizajesDeAlumno(horas)} aterrizajes como alumno piloto (doble comando y solo) ` +
    `del ${dia(fechas[0])} al ${dia(fechas[fechas.length - 1])}, detalladas en ${hojasA === 1 ? "la hoja A1" : `las hojas A1 a A${hojasA}`}. No figuraban en los totales de las hojas anteriores.`
  );
}
