import { describe, expect, it } from "vitest";
import { armarResumenApp } from "@/lib/resumen-app";
import type { Aircraft, Flight, Logbook } from "@/types";

const avion = { id: "a1", registration: "LV-ABC", type: "Cessna 152", is_simulator: false } as Aircraft;
const sim = { id: "s1", registration: "SIM", type: "Simulador", is_simulator: true } as Aircraft;
const vuelo = (date: string, route: string, duration: number, aircraft_id = "a1"): Flight =>
  ({ id: date + route, date, route, duration, landings: 1, aircraft_id, pic_day_tra: duration } as unknown as Flight);
const AD: Record<string, { name: string; label: string; lat: number; lon: number }> = {
  SADF: { name: "San Fernando", label: "San Fernando", lat: -34.45, lon: -58.59 },
  SADL: { name: "La Plata", label: "La Plata", lat: -34.97, lon: -57.89 },
};

describe("armarResumenApp", () => {
  const r = armarResumenApp({
    bitacora: [vuelo("2026-12-01", "SADF SADL", 1.2), vuelo("2026-01-10", "SADF SADL", 2), vuelo("2026-12-02", "LOCAL", 1, "s1")],
    aircraft: [avion, sim],
    logbooks: [{ id: "l1", opening_pic_day_loc: 10 } as unknown as Logbook],
    todayIso: "2026-12-07",
    ubicar: (c) => AD[c] ?? null,
  });

  it("trae los cinco períodos y no cuenta el simulador", () => {
    expect(r.periodos.map((p) => p.clave)).toEqual(["28d", "90d", "6m", "1a", "todo"]);
    const p28 = r.periodos[0];
    expect(p28.stats.flights).toBe(1);
    expect(p28.stats.totalHours).toBeCloseTo(1.2);
  });

  it("suma las horas de apertura sólo a «todo»", () => {
    expect(r.periodos[3].aperturaHoras).toBe(0);
    const todo = r.periodos[4];
    expect(todo.aperturaHoras).toBe(10);
    expect(todo.stats.totalHours).toBeCloseTo(13.2);
    expect(todo.matriz.total).toBeCloseTo(13.2);
  });

  it("nombra y ubica los aeródromos", () => {
    const sadl = r.periodos[4].aerodromos.find((a) => a.icao === "SADL");
    expect(sadl).toMatchObject({ nombre: "La Plata", visits: 2 });
    expect(r.porMes).toHaveLength(12);
  });
});
