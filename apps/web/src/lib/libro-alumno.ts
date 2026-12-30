import type { Aircraft, HorasDeAlumno } from "@/types";
import { horasDeAlumno } from "@/lib/apertura-alumno";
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
 * - **Las hojas foliadas no se corrigen**: sus totales quedan como estaban. Las horas se suman en
 *   los totales de abajo de la última del libro, la que todavía falta foliar (`desde_hoja`): el
 *   total sin ellas queda testado y legible, el nuevo va debajo y se aclara al pie. Desde la
 *   siguiente se arrastran solas.
 *
 * **Van en las columnas de siempre, como piloto de día** (Federico, 2026-12-30): el doble comando
 * y el solo, sobre aeródromo; las navegaciones, en travesía. Hasta la 3.65.4 iban en la columna
 * "Aeroaplicador" testada, como lo había indicado ANAC. Así suman al total general sin excepción
 * (RAAC 61.120(e): se acredita por completo el tiempo solo y en instrucción con doble mando).
 *
 * No es una norma escrita: es un procedimiento indicado de palabra. Por eso el campo se carga a
 * pedido y no hay pantalla. Puro.
 */

type VueloDeAlumno = HorasDeAlumno["vuelos"][number];

/** Las horas de esos vuelos en las columnas de la hoja: las navegaciones en travesía, el resto sobre aeródromo. */
function valoresDe(vuelos: VueloDeAlumno[]): ValoresLibro {
  const nav = horasDeAlumno([{ horas_alumno: { desde_hoja: 1, vuelos: vuelos.map((v) => ({ ...v, dc: 0, vs: 0 })) } }]);
  const local = horasDeAlumno([{ horas_alumno: { desde_hoja: 1, vuelos: vuelos.map((v) => ({ ...v, nav: 0 })) } }]);
  return { ...valoresEnCero(), aeroDiaPiloto: local, travDiaPiloto: nav, aterrizajes: vuelos.reduce((n, v) => n + (v.aterrizajes ?? 0), 0) };
}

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
    valores: valoresDe([v]),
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
 */
export function conHorasDeAlumno(hojas: HojaLibro[], horas: HorasDeAlumno | null | undefined, aviones: Aircraft[], capacidad = RENGLONES_POR_HOJA): HojaLibro[] {
  if (!horas?.vuelos.length) return hojas;
  const total = valoresDe(horas.vuelos);
  // Un libro con menos hojas que las que había al cargarlo: en la última que haya.
  const ajuste = Math.min(Math.max(1, horas.desde_hoja), hojas.length) - 1;
  return [
    ...hojasDeAlumno(horas, aviones, capacidad),
    ...hojas.map((h, i): HojaLibro => {
      if (i < ajuste) return h;
      const siguiente = sumar(h.siguiente, total);
      return i === ajuste ? { ...h, siguiente, siguienteSinAlumno: h.siguiente, alumno: "ajuste" } : { ...h, anterior: sumar(h.anterior, total), siguiente };
    }),
  ];
}

const dia = (iso: string) => iso.split("-").reverse().join("/");

/** La aclaración que va al pie de la hoja donde se suman, en dos renglones. */
export function aclaracionDelAjuste(horas: HorasDeAlumno, hojasA: number): string[] {
  const fechas = horas.vuelos.map((v) => v.fecha).sort();
  const h = (n: number) => n.toFixed(1).replace(".", ",");
  const v = valoresDe(horas.vuelos);
  const partes = [v.aeroDiaPiloto && `${h(v.aeroDiaPiloto)} sobre aeródromo`, v.travDiaPiloto && `${h(v.travDiaPiloto)} de travesía`].filter(Boolean).join(" y ");
  return [
    `ACLARACIÓN: los totales testados son los correctos sin las horas de alumno piloto. A los nuevos, escritos debajo, se les suman ${h(horasDeAlumno([{ horas_alumno: horas }]))} h voladas como alumno piloto (doble comando y solo):`,
    `${partes}, de día, y ${v.aterrizajes} aterrizajes, del ${dia(fechas[0])} al ${dia(fechas[fechas.length - 1])}, detallados en ${hojasA === 1 ? "la hoja A1" : `las hojas A1 a A${hojasA}`}. No figuraban en los totales de las hojas anteriores.`,
  ];
}
