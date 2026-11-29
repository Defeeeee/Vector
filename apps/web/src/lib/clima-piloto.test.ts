import { describe, expect, it } from "vitest";
import { categoria, franjasDelTaf, horaArgentina, leerMetar, techoFt, textoNubes, textoViento, textoVisibilidad } from "./clima-piloto";
import { parsearTaf } from "./meteo-plan";

describe("el METAR", () => {
  it("un día lindo", () => {
    const c = leerMetar("METAR SADF 292200Z 11013KT CAVOK 29/15 Q1012=");
    expect(c.viento).toEqual({ dirT: 110, kt: 13, rafagaKt: null, variaEntre: null });
    expect(c).toMatchObject({ cavok: true, visibilidadM: 10000, tempC: 29, rocioC: 15, qnhHpa: 1012 });
    expect(categoria(c)).toBe("VFR");
    expect(textoViento(c.viento)).toBe("110° 13 kt");
    expect(textoVisibilidad(c)).toBe("10 km o más");
    expect(textoNubes(c)).toBe("Sin nubes bajas");
  });
  it("techo, ráfagas, variable y tiempo", () => {
    const c = leerMetar("SADM 291500Z 23015G27KT 190V260 4000 -RA BR SCT008 BKN012 OVC030 M02/M04 Q1021 RMK PP001");
    expect(c.viento).toEqual({ dirT: 230, kt: 15, rafagaKt: 27, variaEntre: [190, 260] });
    expect(techoFt(c)).toBe(1200);
    expect(categoria(c)).toBe("IFR");
    expect(c.tiempo).toEqual(["lluvia leve", "neblina"]);
    expect(c.tempC).toBe(-2);
    expect(textoNubes(c)).toBe("Dispersas a 800 ft, nublado a 1.200, cubierto a 3.000");
    expect(textoViento(c.viento)).toBe("230° 15 kt, ráfagas 27");
  });
  it("calma, VRB y lo que no trae", () => {
    expect(textoViento(leerMetar("SADF 291000Z 00000KT 9999 FEW040 20/10 Q1015").viento)).toBe("Calma");
    expect(textoViento(leerMetar("SADF 291000Z VRB03KT 9999 SKC 20/10 Q1015").viento)).toBe("Variable 3 kt");
    const roto = leerMetar("SADF 291000Z ////// //// 20/10");
    expect(roto.viento).toBeNull();
    expect(categoria(roto)).toBeNull();
  });
  it("lo que va después de TEMPO no es la observación", () => {
    expect(leerMetar("SAEZ 291200Z 09008KT 9999 SCT030 25/12 Q1014 TEMPO 2000 TSRA").visibilidadM).toBe(10000);
  });
});

describe("el TAF por franjas", () => {
  const taf = parsearTaf(
    "TAF SADF 291100Z 2912/3012 07010KT CAVOK TX29/2918Z TN15/3009Z BECMG 2918/2920 12015G25KT TEMPO 3003/3008 4000 TSRA BKN008 FEW030CB PROB30 3010/3012 0800 FG",
    "2026-11-29T12:00:00Z",
  )!;
  const f = franjasDelTaf(taf);
  it("cada grupo con lo que dice y cómo se lee", () => {
    expect(f.map((x) => x.como)).toEqual(["Desde", "Cambia", "A ratos", "Probable 30 %"]);
    expect(f[0].categoria).toBe("VFR");
    expect(f[0].cond.tempC).toBeNull();
    expect(f[1].cond.viento).toMatchObject({ dirT: 120, kt: 15, rafagaKt: 25 });
    expect(f[1].categoria).toBeNull();
    expect(f[2].categoria).toBe("IFR");
    expect(f[2].cond.tiempo).toEqual(["tormenta con lluvia"]);
    expect(f[3].categoria).toBe("LIFR");
  });
  it("en hora argentina", () => {
    expect(horaArgentina(f[0].desde)).toBe("dom 29 09:00");
    expect(horaArgentina(f[2].desde)).toBe("lun 30 00:00");
  });
});

describe("detalles", () => {
  it("000 con viento es el norte", () => {
    expect(textoViento(leerMetar("SADF 291000Z 00010KT 9999 SKC 20/10 Q1015").viento)).toBe("360° 10 kt");
  });
});
