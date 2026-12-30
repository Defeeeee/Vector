import { PDFDocument } from "pdf-lib";
import { describe, expect, it } from "vitest";
import type { Aircraft, Flight, HorasDeAlumno, Logbook } from "@/types";
import { horasDeAlumno } from "./apertura-alumno";
import { aclaracionDelAjuste, conHorasDeAlumno, hojasDeAlumno } from "./libro-alumno";
import { armarLibro, totalHorasDeVuelo, valoresEnCero } from "./libro-anac";
import { armarPdfDelLibro } from "./libro-anac-armar";
import { requisitosLicencia } from "./pca-progress";
import { openingTotals } from "./summary";

const avion = { id: "a1", user_id: "u", registration: "LV-ABC", icao: "C152", type: "Cessna 152", type_acft: "MONT-T", potencia_hp: 110 } as Aircraft;
// 17 vuelos inventados: 14 de doble comando, uno mixto y una navegación de ida y vuelta.
const horas: HorasDeAlumno = {
  desde_hoja: 2,
  vuelos: [
    ...Array.from({ length: 14 }, (_, i) => ({ fecha: `2025-03-${String(i + 1).padStart(2, "0")}`, matricula: "LV-ABC", dc: 1.1, vs: 0, aterrizajes: 2 })),
    { fecha: "2025-05-10", matricula: "LV-ABC", nav: 1.2, aterrizajes: 1, desde: "AAA", hasta: "BBB" },
    { fecha: "2025-05-10", matricula: "LV-ABC", nav: 1.3, aterrizajes: 1, desde: "BBB", hasta: "AAA" },
    // Desordenado a propósito: va antes que la navegación.
    { fecha: "2025-04-02", matricula: "lv-abc", dc: 0.3, vs: 0.7, aterrizajes: 3 },
  ],
};
// 14 × 1,1 más 1,0 sobre aeródromo; 1,2 más 1,3 de navegación.
const LOCAL = 16.4;
const NAV = 2.5;
const TOTAL = 18.9;
const vuelos = Array.from({ length: 35 }, (_, i) => ({
  id: `f${i}`, user_id: "u", aircraft_id: "a1", date: `2026-0${1 + Math.floor(i / 28)}-${String((i % 28) + 1).padStart(2, "0")}`,
  route: "SADF SAAR", landings: 1, duration: 1.2, purpose: "VP", pic_day_tra: 1.2,
})) as unknown as Flight[];
const libro = () => armarLibro({ vuelos, aeronaves: [avion], apertura: valoresEnCero() });

describe("las hojas de alumno", () => {
  it("van por fecha, con doble comando y solo sobre aeródromo y las navegaciones en travesía", () => {
    const hojas = hojasDeAlumno(horas, [avion]);
    expect(hojas.map((h) => h.renglones.length)).toEqual([15, 2]);
    expect(hojas[0].renglones[14]).toMatchObject({ dia: "02", mes: "04", marcaModelo: "C152", clase: "MONT-T", potencia: "110", horaSalida: "", desde: "" });
    expect(hojas[0].renglones[14].valores).toMatchObject({ aeroDiaPiloto: 1, travDiaPiloto: 0, aeroaplicador: 0 });
    expect(hojas[1].renglones[0].valores).toMatchObject({ aeroDiaPiloto: 0, travDiaPiloto: 1.2 });
    expect(hojas[1].renglones.map((r) => `${r.desde}-${r.hasta}`)).toEqual(["AAA-BBB", "BBB-AAA"]);
    expect(hojas[1].siguiente).toMatchObject({ aeroDiaPiloto: LOCAL, travDiaPiloto: NAV, aeroaplicador: 0, aterrizajes: 33 });
    expect(totalHorasDeVuelo(hojas[1].siguiente)).toBeCloseTo(TOTAL, 6);
    expect(hojas.map((h) => h.cerrada)).toEqual([false, true]);
  });
});

describe("el libro con las horas de alumno", () => {
  it("no toca las hojas anteriores al ajuste, y las suma desde ahí", () => {
    const antes = libro();
    const todas = conHorasDeAlumno(antes, horas, [avion]);
    expect(todas.map((h) => h.alumno)).toEqual(["hoja", "hoja", undefined, "ajuste", undefined]);
    const [uno, dos, tres] = todas.slice(2);
    expect(uno).toEqual(antes[0]);
    expect(dos.anterior).toEqual(antes[1].anterior);
    expect(dos.siguiente).toEqual({ ...antes[1].siguiente, aeroDiaPiloto: LOCAL, travDiaPiloto: antes[1].siguiente.travDiaPiloto + NAV, aterrizajes: antes[1].siguiente.aterrizajes + 33 });
    expect(totalHorasDeVuelo(dos.siguiente)).toBeCloseTo(totalHorasDeVuelo(antes[1].siguiente) + TOTAL, 6);
    // El total sin las de alumno queda guardado sólo ahí, para mostrarlo testado.
    expect(todas.map((h) => h.siguienteSinAlumno)).toEqual([undefined, undefined, undefined, antes[1].siguiente, undefined]);
    expect(tres.anterior).toEqual(dos.siguiente);
    expect(tres.siguiente).toEqual({ ...antes[2].siguiente, aeroDiaPiloto: LOCAL, travDiaPiloto: antes[2].siguiente.travDiaPiloto + NAV, aterrizajes: antes[2].siguiente.aterrizajes + 33 });
  });

  it("sin horas de alumno, el libro es el mismo", () => {
    const antes = libro();
    expect(conHorasDeAlumno(antes, null, [avion])).toBe(antes);
  });

  it("la aclaración dice cuántas, de cuándo y dónde están", () => {
    const renglones = aclaracionDelAjuste(horas, 2);
    expect(renglones).toHaveLength(2);
    const t = renglones.join(" ");
    for (const x of ["testados", "18,9 h", "16,4 sobre aeródromo", "2,5 de travesía", "33 aterrizajes", "01/03/2025", "10/05/2025", "A1 a A2", "alumno piloto"]) expect(t).toContain(x);
    expect(t).not.toMatch(/aeroaplicador/i);
  });

  it("en el PDF van adelante, y la hoja 2 sigue siendo la 2", async () => {
    const rutas: Record<string, unknown> = {
      "/profiles": [{ id: "u", first_name: "Ana", last_name: "Diaz", license_type: "PPA" }],
      "/flights": vuelos, "/aircraft": [avion], "/logbooks": [{ id: "l1", is_default: true, horas_alumno: horas }],
      "/firmas/certificantes": [], "/firmas/dorsos": [],
    };
    const leer = async (r: string) => new Response(JSON.stringify(rutas[r.split("?")[0]] ?? {}));
    const entero = await armarPdfDelLibro(leer, { conDorsos: true });
    expect(entero.ok && (await PDFDocument.load(entero.bytes)).getPageCount()).toBe(5); // 2 de alumno y 3 del libro: sin firmas atrás, sin dorsos
    const una = await armarPdfDelLibro(leer, { hoja: 2, conDorsos: true, vistaPrevia: true });
    expect(una).toMatchObject({ ok: true, hojas: 3, vuelos: 15 });
    expect(await armarPdfDelLibro(leer, { hoja: 4 })).toMatchObject({ ok: false, status: 404 });
  });
});

describe("los totales", () => {
  const libros = [{ horas_alumno: horas } as unknown as Logbook];
  it("suman al total y a nada más (RAAC 61.120(e))", () => {
    expect(horasDeAlumno(libros)).toBe(TOTAL);
    expect(openingTotals(libros, { alumno: false })).toMatchObject({ totalHours: TOTAL, pic: 0, night: 0, landings: 0 });
    const r = requisitosLicencia([], libros);
    expect(r.filter((x) => x.actual > 0).map((x) => [x.clave, x.actual])).toEqual([["total", TOTAL]]);
  });
});
