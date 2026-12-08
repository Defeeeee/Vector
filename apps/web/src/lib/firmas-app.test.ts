import { describe, expect, it } from "vitest";
import { armarFirmas, cargoValido, esPng, textoDeVuelo } from "./firmas-app";
import type { Flight, Profile } from "@/types";
import type { FirmaCertificante } from "./firmas-libro";

const vuelo = (id: string, date: string, extra: Partial<Flight> = {}) => ({ id, date, route: "SADF SADM", purpose: "VP", ...extra }) as Flight;
const perfil = (licencia: string, fecha_ppa: string | null = null) => ({ id: "u1", license_type: licencia, fecha_ppa }) as Profile;

const persona: FirmaCertificante = {
  id: "p1",
  nombre: "JUAN PÉREZ",
  licencia: "INV 123",
  autoridad_id: 5,
  png: "data:image/png;base64,AAA",
  sellos: [
    { id: "s2", etiqueta: "Jefe", autoridad_id: 6, png: "data:image/png;base64,BBB", orden: 1 },
    { id: "s1", etiqueta: "Instructor", autoridad_id: 5, png: "data:image/png;base64,CCC", orden: 0 },
  ],
};

describe("armarFirmas", () => {
  it("escribe los cargos y los vuelos, y cuenta lo que certificó cada uno", () => {
    const f = armarFirmas({
      perfil: perfil("PPA"),
      vuelos: [vuelo("v1", "2026-11-02", { certificante_id: "p1" }), vuelo("v2", "2026-11-05"), vuelo("v3", "2026-10-01", { purpose: "EXA" })],
      libros: [],
      firmas: [persona],
      sugerencias: [{ certificante_id: "p1", nombre_en_vuelos: "J PEREZ", vuelo_ids: ["v2", "v3"], sumar_alias: true }],
      constancias: [{ id: "c1", flight_id: "v3", png: "data:image/png;base64,DDD" }, { id: "c2", flight_id: "zz", png: "x" }],
      titular: null,
    });
    expect(f.personas[0]).toMatchObject({ cargo: "INSTRUCTOR DE VUELO", vuelos: 1, automatica: true });
    expect(f.personas[0].sellos.map((s) => s.id)).toEqual(["s1", "s2"]);
    expect(f.personas[0].sellos[1].cargo).toBe("JEFE DE INSTRUCTORES");
    expect(f.vuelosParaAsociar).toBe(2);
    expect(f.sinCertificante).toBe(2);
    // El examen primero, después los más nuevos.
    expect(f.vuelos.map((v) => v.id)).toEqual(["v3", "v2", "v1"]);
    expect(f.constancias[0].vuelo).toBe("01/10/2026 · SADF SADM · EXA");
    expect(f.constancias[1].vuelo).toBe("Vuelo borrado");
  });

  it("deja afuera los vuelos de cuando era alumno", () => {
    const f = armarFirmas({
      perfil: perfil("PPA", "2026-11-01"),
      vuelos: [vuelo("v1", "2026-10-20"), vuelo("v2", "2026-11-03")],
      libros: [],
      firmas: [],
      sugerencias: [],
      constancias: [],
      titular: "data:image/png;base64,T",
    });
    expect(f.vuelos.map((v) => v.id)).toEqual(["v2"]);
    expect(f.titular).toBe("data:image/png;base64,T");
  });

  it("el alumno no tiene firmas ni libro", () => {
    const f = armarFirmas({ perfil: perfil("ALUMNO"), vuelos: [vuelo("v1", "2026-11-02")], libros: [], firmas: [persona], sugerencias: [], constancias: [], titular: "x" });
    expect(f).toMatchObject({ alumno: true, personas: [], vuelos: [], titular: null });
  });
});

describe("lo que manda la app", () => {
  it("un cargo de la lista del CAD, o nada", () => {
    expect(cargoValido(5)).toBe(5);
    expect(cargoValido("6")).toBe(6);
    expect(cargoValido(999)).toBeNull();
    expect(cargoValido(null)).toBeNull();
  });
  it("sólo PNG en data URL", () => {
    expect(esPng("data:image/png;base64,iVBORw0KGgoAAAANSUhEUg")).toBe(true);
    expect(esPng("data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ")).toBe(false);
    expect(esPng(42)).toBe(false);
  });
  it("el vuelo, escrito como en la web", () => {
    expect(textoDeVuelo({ date: "2026-11-02", route: "SADF", purpose: "" })).toBe("02/11/2026 · SADF");
  });
});
