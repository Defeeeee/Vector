import { describe, expect, it } from "vitest";
import { armarAerodromoApp } from "@/lib/aerodromo-app";
import { getAirport } from "@/lib/airports";
import type { Clima } from "@/lib/clima-servidor";

const ahora = new Date("2026-12-06T15:10:00Z");
const clima = (metar: string, taf = "No disponible"): Clima => ({
  icao: "SADF", metar, taf, category: "UNK", temp: null, windSpeed: null, windDir: null,
  altimHpa: null, dewpointC: null, nearestStation: null, observadoEn: "2026-12-06T15:00:00Z",
});

describe("armarAerodromoApp", () => {
  const sadf = getAirport("SADF")!;

  it("lee el METAR como la ficha de la web", () => {
    const a = armarAerodromoApp(sadf, null, clima("SADF 061500Z 05012G22KT 9999 SCT030 BKN045 27/15 Q1012"), ahora);
    expect(a.icao).toBe("SADF");
    expect(a.clima?.categoria).toBe("VFR");
    expect(a.clima?.techoFt).toBe(4500);
    expect(a.clima?.qnhHpa).toBe(1012);
    expect(a.clima?.vientoDetalle).toBe("Ráfagas de 22 kt");
    expect(a.clima?.densidadFt).toBeGreaterThan(1000);
    // SADF tiene pistas conocidas: la primera cabecera es la de más viento de frente
    expect(a.clima?.pistasConocidas).toBe(true);
    expect(a.clima?.cabeceras.length).toBeGreaterThan(0);
    expect(a.clima!.cabeceras[0].frente).toBeGreaterThan(0);
  });

  it("sin METAR no inventa clima, y sin ficha no dice que no hay NOTAM", () => {
    const a = armarAerodromoApp(sadf, null, clima("No disponible"), ahora);
    expect(a.clima).toBeNull();
    expect(a.ficha).toBeNull();
    expect(a.notams.items).toBeNull();
  });

  it("los NOTAM van con el original y su lectura, los cierres primero", () => {
    const a = armarAerodromoApp(
      sadf,
      {
        icao: "SADF", indicator: "FDO", madhel: null, notamsFuente: "descarga",
        notams: [
          { code: "A1", from: "", to: "", textRaw: "OBST CRANE ERECTED 1NM N OF THR 05", textEsp: "" },
          { code: "A2", from: "", to: "", textRaw: "RWY 05/23 CLSD", textEsp: "" },
        ],
      },
      null,
      ahora,
    );
    expect(a.notams.fuente).toBe("descarga");
    expect(a.notams.items?.[0].codigo).toBe("A2");
    expect(a.notams.items?.[0].original).toBe("RWY 05/23 CLSD");
  });
});
