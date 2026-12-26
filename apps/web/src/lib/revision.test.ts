import { describe, expect, it } from "vitest";
import { anclaDePunto, anclaDeTramo, diaYHora, horasYMinutos, leerPedido, rumbo, totales, type DatosNavegacion, type TramoNav } from "./revision";

const tramo = (x: Partial<TramoNav> = {}): TramoNav => ({ nm: 10, rumbo: 57, magnetico: true, viento_de: null, viento_kt: null, gs: 100, minutos: 6, litros: 2, ...x });
const datos: DatosNavegacion = {
  puntos: [{ codigo: "SADF", nombre: "San Fernando", lat: -34, lon: -58 }, { codigo: "3412S05830W/", nombre: "", lat: -35, lon: -59 }],
  tramos: [tramo()], altitud_ft: 1500, salida: null, avion_tipo: null, tas_kt: null, consumo_lph: null, alternativa: null,
};

describe("la navegación que se revisa", () => {
  it("suma lo que está entero y no da un total al que le falta un tramo", () => {
    expect(totales([tramo(), tramo()])).toEqual({ nm: 20, minutos: 12, litros: 4 });
    expect(totales([tramo(), tramo({ minutos: null })])).toEqual({ nm: 20, minutos: null, litros: 4 });
    expect(totales([])).toEqual({ nm: 0, minutos: null, litros: null });
  });
  it("ancla en el punto o a un tercio del tramo", () => {
    expect(anclaDePunto(datos.puntos[0])).toEqual({ texto: "SADF", lat: -34, lon: -58 });
    const a = anclaDeTramo(datos, 0)!;
    expect(a.texto).toBe("SADF → Punto");
    expect(a.lat).toBeCloseTo(-34.32);
    expect(a.lon).toBeCloseTo(-58.32);
    expect(anclaDeTramo(datos, 1)).toBeNull();
  });
  it("escribe la hora argentina, el tiempo y el rumbo", () => {
    expect(diaYHora("2027-01-01T01:05:00Z")).toBe("31/12 22:05");
    expect(diaYHora("no es fecha")).toBeNull();
    expect(horasYMinutos(66.6)).toBe("1:07");
    expect(horasYMinutos(59.7)).toBe("1:00");
    expect(horasYMinutos(null)).toBe("—");
    expect(rumbo(359.8)).toBe("000°");
  });
});

describe("lo que manda la página", () => {
  const c = { accion: "comentar", nombre: " Juan ", texto: " Ojo ", ancla: "SADF", lat: -34, lon: -58 };
  it("pasa recortado y sin nada de más", () => {
    expect(leerPedido({ ...c, autor: "alumno", revision_id: "x" })).toEqual({ accion: "comentar", cuerpo: { nombre: "Juan", texto: "Ojo", ancla: "SADF", lat: -34, lon: -58 } });
    expect(leerPedido({ accion: "visto", nombre: "Juan", version: 2 })).toEqual({ accion: "visto", cuerpo: { nombre: "Juan", version: 2 } });
  });
  it("media coordenada es ningún lugar", () => {
    expect(leerPedido({ ...c, lon: "x" })?.cuerpo).toMatchObject({ lat: null, lon: null });
    expect(leerPedido({ ...c, lat: 91 })?.cuerpo).toMatchObject({ lat: null, lon: null });
  });
  it("sin nombre, sin texto, muy largo o de otra acción, no pasa", () => {
    for (const malo of [null, "x", { ...c, nombre: " " }, { ...c, texto: "" }, { ...c, texto: "x".repeat(601) }, { ...c, accion: "borrar" }, { accion: "visto", nombre: "J" }]) expect(leerPedido(malo)).toBeNull();
  });
});
