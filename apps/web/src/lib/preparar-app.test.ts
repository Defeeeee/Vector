import { describe, expect, it } from "vitest";
import { solDelDia } from "./sol";
import { altitudesParaLaApp, leerPedidoPreparar, preparar, type AerodromoEntrada, type EntradaPreparar } from "./preparar-app";
import type { FilaAltitud } from "./vientos-por-altitud";

const hhmm = (ms: number | null) => new Date(ms! - 3 * 3600_000).toISOString().slice(11, 16);
const ahora = new Date("2026-12-26T15:00:00Z");

const ad = (rol: AerodromoEntrada["rol"], codigo: string, mas: Partial<AerodromoEntrada> = {}): AerodromoEntrada => ({
  rol, codigo, nombre: codigo, avance: rol === "salida" ? 0 : 1, lat: -34.45, lon: -58.59, pistas: [{ le: "05", he: "23", rumboT: 45 } as never],
  metar: { estacion: codigo, distanciaNm: 0, crudo: `${codigo} 261500Z 05010KT 9999 FEW030 27/15 Q1012`, observado: ahora },
  taf: { estacion: codigo, distanciaNm: 0, crudo: `TAF ${codigo} 261100Z 2612/2712 05010KT 9999 SCT040` },
  metarLeido: true, tafLeido: true, notams: [], ...mas,
});
const fila = (altitudFt: number, minutos: number): FilaAltitud => ({
  altitudFt, motivo: null, esMejor: false,
  datos: { viento: { direccion: 90, velocidad: 10 }, colaKt: 3, cruzadaKt: 4, ladoCruzada: "derecha", gsKt: 98, minutos, minutosAscenso: 5, litros: (minutos / 60) * 24 },
});
const perfil = {
  unidadPeso: "kg" as const, unidadBrazo: "m" as const, vacio: { peso: 500, brazo: 1 }, maxDespegue: 750, maxAterrizaje: null,
  estaciones: [{ id: "adelante", nombre: "Adelante", brazo: 1 }, { id: "nafta", nombre: "Combustible", brazo: 1, combustible: true }],
  envolvente: [[0.8, 400], [1.2, 400], [1.2, 800], [0.8, 800]] as [number, number][],
};
const base = (mas: Partial<EntradaPreparar> = {}): EntradaPreparar => ({
  ahora, salida: ahora, altitudFt: 3500, distanciaNm: 98, hayAvionElegido: true,
  origen: { codigo: "SADF", lat: -34.45, lon: -58.59 }, destino: { codigo: "SAAG", lat: -33.0, lon: -58.6 },
  avion: { tasKt: 95, consumoLh: 24, tanqueL: 92, perfil },
  filas: [fila(1500, 58), fila(3500, 60), fila(5500, 63)], terrenoFt: 100,
  alternativaNm: null, alternativaGsKt: null, litros: 60, cargas: { adelante: 150 },
  minimos: { cruzadoKt: null, techoFt: null, visibilidadM: null },
  aerodromos: [ad("salida", "SADF"), ad("destino", "SAAG")],
  piloto: { estado: "vigente", puede: "Podés volar como piloto al mando y llevar pasajeros.", seccion: "61.060(a)(1)" } as never,
  ...mas,
});
const item = (p: ReturnType<typeof preparar>, clave: string, codigo?: string) => p.items.find((i) => i.clave === clave && (!codigo || i.codigo === codigo))!;

describe("solDelDia", () => {
  it("la puesta en San Fernando, invierno y verano", () => {
    // 6 de julio de 2025: cerca de las 17:58 (ver sol.test.ts).
    const s = solDelDia(new Date("2025-07-06T18:00:00Z"), -34.453, -58.589);
    expect(Math.abs(Number(hhmm(s.puesta).slice(3)) - 57)).toBeLessThanOrEqual(3);
    expect(hhmm(s.puesta).slice(0, 2)).toBe("17");
    expect(s.salida!).toBeLessThan(s.puesta!);
    expect(s.finCrepusculo! - s.puesta!).toBeGreaterThan(20 * 60_000);
    expect(s.finCrepusculo! - s.puesta!).toBeLessThan(35 * 60_000);
  });
  it("es el día de la hora que se pregunta, también cerca de la medianoche UTC", () => {
    const a = solDelDia(new Date("2026-12-26T23:30:00Z"), -34.45, -58.59), b = solDelDia(new Date("2026-12-27T01:00:00Z"), -34.45, -58.59);
    expect(a.puesta).toBe(b.puesta);
  });
  it("sin puesta en la Antártida en diciembre", () => {
    expect(solDelDia(new Date("2026-12-21T15:00:00Z"), -77.87, -34.63).puesta).toBeNull();
  });
});

describe("altitudes", () => {
  it("la mejor es la más rápida, pero no una que pasa rozando el terreno", () => {
    const f = [fila(1500, 58), fila(3500, 60), fila(5500, 63)];
    expect(altitudesParaLaApp(f, 200).find((x) => x.mejor)!.altitudFt).toBe(1500);
    const alto = altitudesParaLaApp(f, 1800);
    expect(alto.find((x) => x.mejor)!.altitudFt).toBe(3500);
    expect(alto[0].baja).toBe(true);
    expect(altitudesParaLaApp(f, 9000).some((x) => x.mejor)).toBe(false);
  });
});

describe("preparar", () => {
  it("todo en orden", () => {
    const p = preparar(base());
    expect(p.minutos).toBe(60);
    expect(p.conViento).toBe(true);
    expect(p.llegada).toBe("2026-12-26T16:00:00.000Z");
    expect(p.items.map((i) => [i.clave, i.estado])).toEqual([["piloto", "ok"], ["luz", "ok"], ["combustible", "ok"], ["peso", "ok"], ["meteo", "ok"], ["meteo", "ok"], ["notam", "ok"], ["notam", "ok"]]);
    // 24 L de vuelo y 12 de reserva: sobran 24 L, una hora.
    expect(p.combustible).toMatchObject({ minimoL: 36, reservaMin: 30 });
    expect(p.combustible!.sobraMin).toBeCloseTo(60, 5);
  });

  it("la alternativa suma al mínimo y corre la ventana", () => {
    const p = preparar(base({ alternativaNm: 47.5, aerodromos: [ad("salida", "SADF"), ad("destino", "SAAG"), ad("alternativa", "SAAK")] }));
    expect(p.combustible!.alternativaL).toBeCloseTo(12, 5);
    expect(p.combustible!.minimoL).toBe(48);
  });

  it("llegar de noche avisa y sube la reserva a 45 minutos", () => {
    const p = preparar(base({ salida: new Date("2026-12-26T23:30:00Z") }));
    expect(p.sol!.deNoche).toBe(true);
    expect(item(p, "luz").estado).toBe("mirar");
    expect(p.combustible!.reservaMin).toBe(45);
  });

  it("los litros: no alcanzan, no entran o no se sabe", () => {
    expect(item(preparar(base({ litros: 30 })), "combustible")).toMatchObject({ estado: "mal", titulo: "Faltan 6 L" });
    expect(item(preparar(base({ litros: null })), "combustible").estado).toBe("nose");
    expect(item(preparar(base({ avion: { tasKt: 95, consumoLh: 24, tanqueL: 30, perfil } })), "combustible").titulo).toMatch(/No entra/);
  });

  it("el peso usa los litros que cargás y dice cuando no da", () => {
    expect(preparar(base()).peso!.despegue).toBeCloseTo(500 + 150 + 60 * 0.72, 5);
    expect(item(preparar(base({ cargas: { adelante: 240 } })), "peso").estado).toBe("mal");
    expect(item(preparar(base({ cargas: null })), "peso").estado).toBe("nose");
    expect(item(preparar(base({ avion: { tasKt: 95, consumoLh: 24, tanqueL: 92, perfil: null } })), "peso").estado).toBe("nose");
  });

  it("tus mínimos: el cruzado con la ráfaga, contra la mejor pista", () => {
    const viento = { metar: { estacion: "SAAG", distanciaNm: 0, crudo: "SAAG 261500Z 13515G25KT 9999 FEW030 27/15 Q1012", observado: ahora } };
    const con = (cruzadoKt: number | null) => item(preparar(base({ minimos: { cruzadoKt, techoFt: null, visibilidadM: null }, aerodromos: [ad("salida", "SADF"), ad("destino", "SAAG", viento)] })), "meteo", "SAAG");
    expect(con(10).estado).toBe("mal");
    expect(con(10).titulo).toMatch(/Cruzado de 25 kt con la ráfaga, tu mínimo es 10/);
    expect(con(null).estado).toBe("ok");
  });

  it("lo que puede pasar a ratos se mira, no se da por hecho", () => {
    const taf = { estacion: "SAAG", distanciaNm: 0, crudo: "TAF SAAG 261100Z 2612/2712 05010KT 9999 SCT040 TEMPO 2615/2618 2000 TSRA BKN008CB" };
    const i = item(preparar(base({ aerodromos: [ad("salida", "SADF"), ad("destino", "SAAG", { taf })] })), "meteo", "SAAG");
    expect(i.estado).toBe("mirar");
    expect(`${i.titulo} ${i.detalle}`).toMatch(/a ratos/);
  });

  it("un BECMG cambia lo que nombra y deja lo demás", () => {
    const taf = { estacion: "SAAG", distanciaNm: 0, crudo: "TAF SAAG 261100Z 2612/2712 05010KT 9999 SCT040 BECMG 2613/2614 BKN008" };
    const a = preparar(base({ aerodromos: [ad("salida", "SADF"), ad("destino", "SAAG", { taf, metar: null })] })).aerodromos[1];
    expect(a.estado).toBe("mal");
    expect(a.condiciones[0].viento).toBe("050° 10 kt");
  });

  it("no sé no es que está bien", () => {
    const p = preparar(base({ piloto: null, aerodromos: [ad("salida", "SADF"), ad("destino", "SAAG", { metar: null, taf: null, notams: null })] }));
    expect(item(p, "piloto").estado).toBe("nose");
    expect(item(p, "meteo", "SAAG").estado).toBe("nose");
    expect(item(p, "notam", "SAAG").estado).toBe("nose");
    const sinTaf = preparar(base({ salida: new Date("2026-12-28T15:00:00Z") }));
    expect(item(sinTaf, "meteo", "SAAG").estado).toBe("nose");
    expect(sinTaf.aerodromos[1].peros.join()).toMatch(/todavía no cubre/);
  });

  it("un NOTAM que cierra a esa hora es lo primero; el de otro horario se cuenta", () => {
    const n = (textRaw: string, from = "2026-12-26 12:00:00", to = "2026-12-26 20:00:00") => ({ code: "A1/26", from, to, textRaw, textEsp: textRaw });
    const con = (l: ReturnType<typeof n>[]) => preparar(base({ aerodromos: [ad("salida", "SADF"), ad("destino", "SAAG", { notams: l })] }));
    expect(item(con([n("AD CLSD")]), "notam", "SAAG").estado).toBe("mal");
    expect(item(con([n("AD CLSD", "2026-12-28 12:00:00", "2026-12-28 20:00:00")]), "notam", "SAAG").estado).toBe("ok");
    expect(item(con([n("ALGO QUE NO SE RECONOCE")]), "notam", "SAAG").estado).toBe("mirar");
  });

  it("sin viento usa la TAS y lo dice", () => {
    const p = preparar(base({ filas: null }));
    expect(p.conViento).toBe(false);
    expect(p.minutos).toBeCloseTo((98 / 95) * 60, 5);
    expect(p.sinAltitudes).toMatch(/pronóstico/);
  });
});

describe("leerPedidoPreparar", () => {
  const bueno = { puntos: [{ codigo: "sadf", lat: -34.4, lon: -58.5 }, { codigo: "SAAG", lat: -33, lon: -58.6 }], altitudFt: 3500, salida: "2026-12-26T18:00:00Z" };
  it("lee lo que viene y deja en null lo que no", () => {
    const p = leerPedidoPreparar({ ...bueno, litros: "60", cargas: { a: 80, b: -3 }, minimos: { cruzadoKt: 12 } });
    if ("error" in p) throw new Error(p.error);
    expect(p.puntos[0].codigo).toBe("SADF");
    expect(p.litros).toBeNull();
    expect(p.cargas).toEqual({ a: 80 });
    expect(p.minimos).toEqual({ cruzadoKt: 12, techoFt: null, visibilidadM: null });
  });
  it("rechaza lo que no sirve", () => {
    expect(leerPedidoPreparar(null)).toHaveProperty("error");
    expect(leerPedidoPreparar({ ...bueno, puntos: [bueno.puntos[0]] })).toHaveProperty("error");
    expect(leerPedidoPreparar({ ...bueno, salida: "ayer" })).toHaveProperty("error");
    expect(leerPedidoPreparar({ ...bueno, altitudFt: 99999 })).toHaveProperty("error");
  });
});

describe("sin saber cuánto se tarda", () => {
  it("no le pone hora al destino", () => {
    const r = preparar(base({ avion: null, hayAvionElegido: false, filas: null }));
    expect(r.aerodromos.map((a) => a.hora === null)).toEqual(r.aerodromos.map((a) => a.rol !== "salida"));
    expect(r.items.filter((i) => i.clave === "meteo" && i.codigo === r.aerodromos.at(-1)!.codigo)[0].titulo).not.toMatch(/a las/);
  });
});
