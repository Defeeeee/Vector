import { describe, expect, it } from "vitest";
import { catalogoServidor } from "./catalogo-servidor";
import { formularioDesdeLaApp, leerRutaParaPlan } from "./plan-desde-ruta";
import { resolverPunto } from "./resolucion-puntos";

const resolver = (q: string, desde: string, hasta: string) => resolverPunto(q, { desde, hasta }, catalogoServidor).punto;
const piloto = { comandante: "PILOTO", telefono: "", nombre: "PILOTO", licencia: "" };
const avion = { id: "a1", user_id: "u", registration: "LV-ABC", icao: "C152", type: "Cessna 152", cruise_tas_kt: 95, fuel_burn_lph: 24 };

describe("el plan desde el Mapa de la app", () => {
  const r = leerRutaParaPlan({
    tokens: ["SADF", "benavidez", "SAAK"], puntos: [null, { nombre: "Benavídez", lat: -34.41, lon: -58.69 }, null],
    altitudFt: 3500, minutos: 42.4, distanciaNm: 60, litros: 60, salida: "2026-12-26T21:30:00.000Z", alternativa: "SAAG", conViento: true,
  })!;
  const f = formularioDesdeLaApp(r, avion, piloto, resolver);

  it("llena la ruta, el nivel, la velocidad, la salida y la alternativa", () => {
    expect(f.salida?.codigo).toBe("SADF");
    expect(f.destino?.codigo).toBe("SAAK");
    expect(f.ruta).toMatch(/^DCT 3425S05841W DCT$/);
    expect(f.velocidad).toBe("N0095");
    expect(f.nivel).toBe("A035");
    expect([f.dofUtc, f.eobtUtc]).toEqual(["2026-12-26", "2130"]);
    expect(f.altn1?.codigo).toBe("SAAG");
    expect(f.matricula.replace("-", "")).toBe("LVABC");
  });
  it("la duración y la autonomía se sugieren, no se llenan", () => {
    expect(f.eet).toBe("");
    expect(f.autonomia).toBe("");
    expect(f.sugerencias.eet?.valor).toBe("0042");
    expect(f.sugerencias.autonomia?.valor).toBe("0230");
  });
  it("sin avión ni hora no inventa", () => {
    const g = formularioDesdeLaApp({ ...r, salida: null, litros: null }, null, piloto, resolver);
    expect([g.velocidad, g.eobtUtc]).toEqual(["", ""]);
    expect(g.sugerencias.autonomia).toBeUndefined();
  });
  it("un pedido roto es null", () => {
    expect(leerRutaParaPlan({ tokens: ["SADF"] })).toBeNull();
    expect(leerRutaParaPlan("x")).toBeNull();
  });
});
