import { describe, expect, it } from "vitest";
import { armarPlanApp, resumenPlanApp } from "@/lib/plan-app";
import type { PlanGuardado } from "@/lib/plan-de-vuelo-servidor";

const formulario = {
  version: 1, aircraftId: "a1", matricula: "LV-S048", reglas: "V", tipoVuelo: "G", numero: "", tipoAeronave: "C152", estela: "L", equipo: "SDGZ", vigilancia: "C",
  salida: { codigo: "SADM", nombre: "Morón" }, velocidad: "N0095", nivel: "VFR", ruta: "DCT",
  destino: { codigo: "SADL", nombre: "La Plata" }, eet: "0045", altn1: null, altn2: null, otros: { PER: "A" }, autonomia: "0300", personas: "2",
  radio: { u: false, v: true, e: false }, supervivencia: { s: false, p: false, d: false, m: false, j: false }, chalecos: { j: false, l: false, f: false, u: false, v: false },
  botes: { d: false, numero: "", capacidad: "", c: false, color: "" }, colorMarcas: "BLANCO Y ROJO", observaciones: "", piloto: "LUCIA FERRARI PPA 12345678", presentadoPor: "", oficina: "SADF",
  dofUtc: "2026-12-07", eobtUtc: "1830",
};
const base: PlanGuardado = {
  id: "p1", aircraft_id: "a1", completo: true, salida: "SADM", destino: "SADL", matricula: "LV-S048", dof: "2026-12-07", eobt: "1830",
  descargado_at: null, enviado_at: null, created_at: "2026-12-06T12:00:00Z", updated_at: "2026-12-06T12:00:00Z", formulario, demoras: [], envios: [],
};

describe("plan-app", () => {
  it("escribe la salida en hora argentina y en UTC", () => {
    const r = resumenPlanApp(base);
    expect(r.salidaArgentina).toBe("lun 7 dic 15:30");
    expect(r.salidaUtc).toBe("07/12 1830Z");
    expect(r.estado).toBe("listo");
  });

  it("los estados: presentado, cancelado, volado", () => {
    expect(resumenPlanApp({ ...base, enviado_at: "x" }).estado).toBe("presentado");
    expect(resumenPlanApp({ ...base, enviado_at: "x", cancelado_at: "y" }).estado).toBe("cancelado");
    expect(resumenPlanApp({ ...base, vuelo_id: "v" }).estado).toBe("volado");
  });

  it("un plan completo trae el FPL, la ruta para el Mapa y lo de registrar sin horarios", () => {
    const p = armarPlanApp(base, [], "2026-12-06T12:00:00Z");
    expect(p.completo).toBe(true);
    expect(p.fpl).toContain("(FPL-LVS048-VG");
    expect(p.mapa.ruta).toBe("SADM SADL");
    expect(p.registrar).toEqual({ aircraftId: "a1", ruta: "SADM SADL", fecha: "2026-12-07" });
    expect(p.puedeMandar).toBe(true);
    expect(p.puedeDemorar).toBe(false);
  });

  it("presentado: la demora cambia la salida vigente", () => {
    const p = armarPlanApp({ ...base, enviado_at: "x", demoras: [{ dof: "2026-12-07", eobt: "1915" }] }, [], "2026-12-06T12:00:00Z");
    expect(p.salidaUtc).toBe("07/12 1915Z");
    expect(p.puedeDemorar).toBe(true);
    expect(p.puedeMandar).toBe(false);
    expect(p.fpl).toContain("-SADM1915-");
  });

  it("incompleto: sin FPL y con lo que falta", () => {
    const p = armarPlanApp({ ...base, completo: false, formulario: { ...formulario, destino: null } }, [], "2026-12-06T12:00:00Z");
    expect(p.fpl).toBeNull();
    expect(p.completo).toBe(false);
    expect(p.errores.length).toBeGreaterThan(0);
  });
});
