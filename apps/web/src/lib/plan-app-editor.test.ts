import { describe, expect, it } from "vitest";
import { formularioVacio } from "@/lib/formulario-plan";
import type { OficinaUbicada } from "@/lib/oficinas-aro";
import { completarFormularioApp, oficinasParaElegir, type AerodromoConocido } from "@/lib/plan-app-editor";

const AD: Record<string, AerodromoConocido> = {
  SADM: { icao: "SADM", label: "Morón", name: "Morón", lat: -34.676, lon: -58.643 },
  SADL: { icao: "SADL", label: "La Plata", name: "La Plata", lat: -34.972, lon: -57.895 },
};
const buscar = (c: string) => AD[c] ?? null;
const of = (oaci: string, nombre: string, lat?: number, lon?: number): OficinaUbicada => ({ oaci, nombre, lat, lon, aftn: "", correo: "", telefonos: "", fir: "" });
const OFICINAS = [of("SADF", "San Fernando", -34.453, -58.59), of("SAEZ", "Ezeiza", -34.822, -58.536), of("SADL", "La Plata", -34.972, -57.895)];

describe("completarFormularioApp", () => {
  it("completa nombre y coordenadas de un código escrito a mano", () => {
    const f = completarFormularioApp({ ...formularioVacio(), salida: { codigo: "sadm", nombre: "" }, destino: { codigo: "SADL", nombre: "" } }, buscar, OFICINAS);
    expect(f.salida).toEqual({ codigo: "SADM", nombre: "Morón", lat: -34.676, lon: -58.643 });
    expect(f.destino?.nombre).toBe("La Plata");
  });

  it("deja un código desconocido como está y vacía uno en blanco", () => {
    const f = completarFormularioApp({ ...formularioVacio(), salida: { codigo: "ZZZZ", nombre: "" }, altn1: { codigo: " ", nombre: "" } }, buscar, OFICINAS);
    expect(f.salida).toEqual({ codigo: "ZZZZ", nombre: "" });
    expect(f.altn1).toBeNull();
  });

  it("propone la oficina más cercana sin pisar una elegida", () => {
    const base = { ...formularioVacio(), salida: { codigo: "SADM", nombre: "" } };
    expect(completarFormularioApp(base, buscar, OFICINAS).oficina).toBe("SAEZ");
    expect(completarFormularioApp({ ...base, oficina: "SADF" }, buscar, OFICINAS).oficina).toBe("SADF");
    expect(completarFormularioApp({ ...base, salida: { codigo: "SADL", nombre: "" } }, buscar, OFICINAS).oficina).toBe("SADL");
  });
});

describe("oficinasParaElegir", () => {
  it("pone las cercanas primero", () => {
    const f = completarFormularioApp({ ...formularioVacio(), salida: { codigo: "SADL", nombre: "" } }, buscar, OFICINAS);
    const l = oficinasParaElegir(f, OFICINAS);
    expect(l[0]).toEqual({ oaci: "SADL", nombre: "La Plata", cerca: true });
    expect(l).toHaveLength(3);
  });
});
