import { describe, expect, it } from "vitest";
import { armarHangar, estadoCma, fechaEscrita, formularioDeAvion, formularioDePack, formularioDePerfil, aperturaDelPedido, totalDeApertura } from "./hangar-app";
import type { Aircraft, FlightPack, Logbook, PilotDocument, Profile } from "@/types";

const perfil = (licencia: string, extra: Partial<Profile> = {}) =>
  ({ id: "u1", first_name: "Lucía", last_name: "Ferrari", license_type: licencia, licencia_numero: "123", legajo: "L9", fecha_ppa: null, ...extra }) as Profile;

const libro = (extra: Partial<Logbook> = {}) =>
  ({
    id: "l1", user_id: "u1", name: "Mi libro", is_default: true, created_at: "", flight_count: 12,
    opening_landings: 40, opening_pic_day_loc: 10, opening_pic_day_tra: 5.5, opening_pic_night_loc: 0, opening_pic_night_tra: 0,
    opening_sic_day_loc: 0, opening_sic_day_tra: 0, opening_sic_night_loc: 0, opening_sic_night_tra: 0,
    opening_imc_pil: 2, opening_imc_cop: 0, opening_capota: 3, ...extra,
  }) as Logbook;

const avion = (extra: Partial<Aircraft> = {}) =>
  ({ id: "a1", user_id: "u1", registration: "LV-ABC", icao: "C152", type: "Cessna 152", type_acft: "MONT-T", cruise_tas_kt: 95, ...extra }) as Aircraft;

const base = { aviones: [] as Aircraft[], packs: [] as FlightPack[], documentos: [] as PilotDocument[], libros: [] as Logbook[], checklists: [], todayIso: "2026-12-07" };

describe("fechaEscrita", () => {
  it("escribe la fecha sin pasar por Date", () => {
    expect(fechaEscrita("2027-05-10")).toBe("10 may 2027");
    expect(fechaEscrita("2026-12-01T00:00:00Z")).toBe("1 dic 2026");
    expect(fechaEscrita(null)).toBe("");
    expect(fechaEscrita("ayer")).toBe("");
  });
});

describe("estadoCma", () => {
  const cma = (fecha: string) => ({ kind: "cma", expiry_date: fecha }) as PilotDocument;
  it("vencido en rojo, a menos de 30 días en amarillo y el resto en verde", () => {
    expect(estadoCma(cma("2026-12-01"), "2026-12-07")?.tono).toBe("mal");
    expect(estadoCma(cma("2026-12-20"), "2026-12-07")).toMatchObject({ tono: "aviso", detalle: "Faltan 13 días" });
    expect(estadoCma(cma("2027-05-10"), "2026-12-07")).toMatchObject({ tono: "ok", venceTexto: "10 may 2027" });
  });
  it("sin CMA cargado no inventa nada", () => {
    expect(estadoCma(undefined, "2026-12-07")).toBeNull();
  });
});

describe("armarHangar", () => {
  it("al piloto le da sus libros con la apertura sumada como en el papel", () => {
    const h = armarHangar({ ...base, perfil: perfil("PPA"), libros: [libro()] });
    expect(h.alumno).toBe(false);
    expect(h.libros?.[0]).toMatchObject({ nombre: "Mi libro", vuelos: 12, renglones: 15, totalApertura: 15.5 });
    expect(h.horasDeAntes).toBeNull();
    expect(h.perfil).toMatchObject({ licenciaNumero: "123", legajo: "L9", pideFechaPpa: false });
  });

  it("al alumno no le da libros, número de licencia ni legajo, y sí sus horas de antes", () => {
    const h = armarHangar({ ...base, perfil: perfil("ALUMNO"), libros: [libro({ apertura_ppa: { doble_mando: 12, solo: 3, solo_travesia: 1, instruccion_nocturna: 0, aterrizajes_nocturnos: 0, travesia_larga: false } })] });
    expect(h.alumno).toBe(true);
    expect(h.libros).toBeNull();
    expect(h.perfil.licenciaNumero).toBeNull();
    expect(h.perfil.legajo).toBeNull();
    expect(h.perfil.pideFechaPpa).toBe(true);
    expect(h.horasDeAntes).toMatchObject({ doble_mando: 12, solo: 3 });
  });

  it("marca los aviones incompletos (no los simuladores) y nombra su checklist", () => {
    const h = armarHangar({
      ...base,
      perfil: perfil("PPA"),
      aviones: [avion(), avion({ id: "a2", registration: "LV-XYZ", datos_completos: false, checklist_id: "c1", cruise_tas_kt: undefined }), avion({ id: "a3", registration: "SIM", is_simulator: true, datos_completos: false })],
      checklists: [{ id: "c1", nombre: "Tecnam" }],
    });
    expect(h.incompletos).toEqual(["LV-XYZ"]);
    expect(h.aviones[1]).toMatchObject({ incompleto: true, checklist: "Tecnam", tas: null });
    expect(h.aviones[0]).toMatchObject({ tas: 95, consumo: null });
  });

  it("los packs con sus matrículas y la fecha escrita", () => {
    const h = armarHangar({
      ...base,
      perfil: perfil("PPA"),
      aviones: [avion()],
      packs: [{ id: "p1", user_id: "u1", name: "Pack 10", total_hours: 10, remaining_hours: 6.54, created_at: "", start_date: "2026-11-06T00:00:00Z", is_active: true, aircraft_ids: ["a1", "borrado"] }],
    });
    expect(h.packs[0]).toMatchObject({ restan: 6.5, matriculas: "LV-ABC", inicio: "2026-11-06", inicioTexto: "6 nov 2026" });
  });
});

describe("formularioDePerfil", () => {
  it("al alumno no le manda número de licencia ni legajo (los borraría)", () => {
    const f = formularioDePerfil(perfil("ALUMNO"), { nombre: "Lucía", apellido: "Ferrari", licencia: "alumno", licenciaNumero: "999" });
    expect(f).toBeInstanceOf(FormData);
    const fd = f as FormData;
    expect(fd.get("license_type")).toBe("ALUMNO");
    expect(fd.has("licencia_numero")).toBe(false);
    expect(fd.has("whatsapp_phone")).toBe(false);
  });

  it("pide la fecha de la PPA a quien deja de ser alumno", () => {
    expect(formularioDePerfil(perfil("ALUMNO"), { nombre: "L", apellido: "F", licencia: "PPA" })).toEqual({ error: "Falta la fecha en que rendiste la PPA." });
    const f = formularioDePerfil(perfil("ALUMNO"), { nombre: "L", apellido: "F", licencia: "PPA", fechaPpa: "2026-11-30" }) as FormData;
    expect(f.get("fecha_ppa")).toBe("2026-11-30");
    expect(f.get("licencia_numero")).toBe("");
  });

  it("a quien nunca fue alumno no le pide ni le manda la fecha", () => {
    const f = formularioDePerfil(perfil("PPA"), { nombre: "L", apellido: "F", licencia: "PCA", fechaPpa: "2020-01-01" }) as FormData;
    expect(f.has("fecha_ppa")).toBe(false);
  });
});

describe("formularioDeAvion", () => {
  it("manda todos los campos, con el par del simulador", () => {
    const f = formularioDeAvion({ matricula: "lv-abc", modelo: "Cessna 152", icao: "c152", categoria: "MONT-T", simulador: true, tas: 95, consumo: "24", tanque: null }, "a1") as FormData;
    expect(f.get("id")).toBe("a1");
    expect(f.get("registration")).toBe("LV-ABC");
    expect(f.get("icao")).toBe("C152");
    expect(f.getAll("is_simulator")).toEqual(["false", "true"]);
    expect(f.get("cruise_tas_kt")).toBe("95");
    expect(f.get("fuel_burn_lph")).toBe("24");
    expect(f.get("fuel_capacity_l")).toBe("");
  });
  it("sin matrícula no hay avión", () => {
    expect(formularioDeAvion({ modelo: "Cessna" })).toEqual({ error: "Falta la matrícula." });
  });
});

describe("formularioDePack", () => {
  it("lleva los aviones y, al editar, si está activo", () => {
    const f = formularioDePack({ nombre: "Pack", total: 10, avionIds: ["a1", "a2"], inicio: "2026-12-01", activo: false }, "p1") as FormData;
    expect(f.getAll("aircraft_ids")).toEqual(["a1", "a2"]);
    expect(f.get("is_active")).toBe("false");
    expect(f.get("start_date")).toBe("2026-12-01");
  });
  it("las horas van en positivo", () => {
    expect(formularioDePack({ nombre: "Pack", total: 0 })).toEqual({ error: "Las horas del pack van en positivo." });
  });
});

describe("aperturaDelPedido", () => {
  it("redondea, pone en cero lo que falta y suma sólo los tiempos de vuelo", () => {
    const a = aperturaDelPedido({ landings: 12.4, pic_day_loc: "10.04", sic_day_tra: 2, imc_pil: 5, capota: -1 });
    expect(a).toMatchObject({ landings: 12, pic_day_loc: 10, sic_day_tra: 2, imc_pil: 5, capota: 0, pic_night_tra: 0 });
    expect(totalDeApertura(a)).toBe(12);
  });
});
