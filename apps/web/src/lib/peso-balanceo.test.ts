import { describe, expect, it } from "vitest";
import { calcularPesoBalanceo, dentroDeEnvolvente, faltaEnPerfil, leerPerfil, pesoDeCombustible, perfilParaEmpezar, type PerfilPesoBalanceo } from "./peso-balanceo";
import { combustibleVfr, litrosPorTramo } from "./combustible";

// Un avión inventado, con números redondos para hacer la cuenta a mano.
const avion: PerfilPesoBalanceo = {
  unidadPeso: "kg",
  unidadBrazo: "m",
  vacio: { peso: 500, brazo: 1 },
  estaciones: [
    { id: "delanteros", nombre: "Piloto y acompañante", brazo: 1, max: 200 },
    { id: "equipaje", nombre: "Equipaje", brazo: 2, max: 20 },
    { id: "combustible", nombre: "Combustible", brazo: 1.5, max: 100, combustible: true },
  ],
  maxDespegue: 750,
  maxAterrizaje: null,
  envolvente: [
    [0.9, 500],
    [1.2, 500],
    [1.2, 750],
    [1.0, 750],
    [0.9, 650],
  ],
};

describe("la envolvente", () => {
  it("adentro, afuera y sobre el borde", () => {
    expect(dentroDeEnvolvente(avion.envolvente, [1.1, 600])).toBe(true);
    expect(dentroDeEnvolvente(avion.envolvente, [1.3, 600])).toBe(false);
    expect(dentroDeEnvolvente(avion.envolvente, [0.92, 740])).toBe(false);
    expect(dentroDeEnvolvente(avion.envolvente, [1.2, 600])).toBe(true);
  });
});

describe("la cuenta", () => {
  it("peso, momento y CG al despegue y al aterrizaje", () => {
    // 500·1 + 150·1 + 10·2 + 50 L·0,72·1,5 = 500 + 150 + 20 + 54 = 724 kg·m, con 696 kg.
    const r = calcularPesoBalanceo(avion, { delanteros: 150, equipaje: 10, combustible: 50 }, 20);
    expect(r.despegue.peso).toBeCloseTo(696);
    expect(r.despegue.momento).toBeCloseTo(724);
    expect(r.despegue.cg).toBeCloseTo(724 / 696);
    expect(r.despegue.dentro).toBe(true);
    // Se queman 20 L: 14,4 kg en el brazo del combustible.
    expect(r.aterrizaje.peso).toBeCloseTo(696 - 14.4);
    expect(r.aterrizaje.momento).toBeCloseTo(724 - 14.4 * 1.5);
    expect(r.avisos).toEqual([]);
  });
  it("avisa el exceso de una estación, del máximo y del CG", () => {
    const r = calcularPesoBalanceo(avion, { delanteros: 230, equipaje: 30, combustible: 100 }, 0);
    expect(r.avisos.some((a) => a.startsWith("Piloto y acompañante"))).toBe(true);
    expect(r.avisos.some((a) => a.startsWith("Equipaje"))).toBe(true);
    expect(r.despegue.excedeMaximo).toBe(true);
    expect(r.avisos.some((a) => a.includes("más que el máximo de 750"))).toBe(true);
  });
  it("avisa si el vuelo quema más de lo cargado", () => {
    expect(calcularPesoBalanceo(avion, { delanteros: 80, combustible: 10 }, 30).avisos[0]).toContain("quema 30 L");
  });
  it("en libras el combustible pesa en libras", () => {
    expect(pesoDeCombustible(10, "lb")).toBeCloseTo(7.2 * 2.20462);
  });
});

describe("lo guardado", () => {
  it("se lee y se limpia", () => {
    const p = leerPerfil(JSON.parse(JSON.stringify(avion)));
    expect(p).toEqual(avion);
    expect(leerPerfil({ vacio: { peso: "x" } })).toBeNull();
    expect(leerPerfil(null)).toBeNull();
  });
  it("dice lo que falta para hacer la cuenta", () => {
    expect(faltaEnPerfil(avion)).toEqual([]);
    expect(faltaEnPerfil(perfilParaEmpezar())).toContain("la envolvente (tres puntos o más)");
  });
});

describe("el combustible (RAAC 91.151)", () => {
  it("30 minutos de reserva de día y 45 de noche", () => {
    expect(combustibleVfr({ minutosVuelo: 60, consumoLh: 24, noche: false })).toEqual({ vueloL: 24, reservaMin: 30, reservaL: 12, minimoL: 36 });
    expect(combustibleVfr({ minutosVuelo: 60, consumoLh: 24, noche: true })?.minimoL).toBe(42);
    expect(combustibleVfr({ minutosVuelo: 0, consumoLh: 24, noche: false })).toBeNull();
  });
  it("por tramo, a la TAS sin viento", () => {
    expect(litrosPorTramo([50, 25], 100, 24)).toEqual([12, 6]);
  });
});
