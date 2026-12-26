import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { CIRCUITOS_AIP, circuitoDe, leerCircuito } from "./circuito";
import { RAAC_91_128 } from "./__fixtures__/raac-91-128";

const cabeceras = (rumbo: number, a: string, b: string) => [{ nombre: a, rumboT: rumbo }, { nombre: b, rumboT: (rumbo + 180) % 360 }];
const AIP = path.join(process.cwd(), "src", "data", "aip");
const junto = (s: string) => s.replace(/\s+/g, " ");

describe("de qué lado", () => {
  const caso = (t: string, rumbo = 42, a = "05", b = "23") => leerCircuito([t], cabeceras(rumbo, a, b), "MADHEL").lados;
  it("por un punto cardinal", () => {
    expect(caso("El circuito de tránsito se efectuará exclusivamente al NW del RCL 05/23")).toEqual({ "05": "I", "23": "D" });
    expect(caso("El circuito de tránsito, será exclusivamente hacia el SE del RCL 05/23")).toEqual({ "05": "D", "23": "I" });
    expect(caso("El circuito de tránsito se realizará exclusivamente al Sudoeste de la pista", 142, "15", "33")).toEqual({ "15": "D", "33": "I" });
    expect(caso("El circuito de tránsito se realizará al N / NW de la RWY", 98, "10", "28")).toEqual({ "10": "I", "28": "D" });
  });
  it("por derecha o por izquierda", () => {
    expect(caso("ACFT con motor deberán realizar el circuito de tránsito con virajes por izquierda a 1000 M del AD")).toEqual({ "05": "I", "23": "I" });
    expect(caso("El sentido de circuito de tránsito para cabecera de pista 29, se deberá realizar por derecha", 100, "11", "29")).toEqual({ "11": "I", "29": "D" });
  });
  it("sólo para la pista que nombra", () => {
    const c = [...cabeceras(141, "15", "33"), ...cabeceras(41, "05", "23")];
    expect(leerCircuito(["El circuito de tránsito se realizará al NW del RCL 05/23"], c, "MADHEL").lados).toEqual({ "15": "I", "33": "I", "05": "I", "23": "D" });
  });
  it("una distancia hacia los extremos no es un lado", () => {
    expect(caso("El circuito de tránsito se efectuará a una distancia MAX de 500 M al NE y al SW de los extremos de RWY 04/22", 30, "04", "22")).toEqual({ "04": "I", "22": "I" });
  });
  it("lo que no se entiende es null, no izquierda (invariante 2)", () => {
    expect(caso("El circuito de tránsito al S del AD se realizará a una distancia superior a 500 M", 88, "08", "26")).toEqual({ "08": null, "26": null });
    expect(caso("El circuito de tránsito se realizará al N / NW de la RN N° 33")).toEqual({ "05": null, "23": null });
    // Casi en la prolongación de la pista: no hay lado.
    expect(caso("El circuito de tránsito se realizará al N del RCL", 5, "36", "18")).toEqual({ "36": null, "18": null });
  });
  it("sin nada publicado, la regla general, que sigue en la norma", () => {
    expect(leerCircuito([], cabeceras(42, "05", "23"), "MADHEL")).toMatchObject({ lados: { "05": "I", "23": "I" }, fuente: "RAAC 91.128" });
    expect(RAAC_91_128()).toContain("harán todos los virajes hacia la izquierda al aproximarse para aterrizar");
  });
});

describe("a qué altura", () => {
  const caso = (...t: string[]) => { const c = leerCircuito(t, cabeceras(42, "05", "23"), "MADHEL"); return [c.alturaFt, c.alturaMaxFt]; };
  it("fija, tope o ninguna", () => {
    expect(caso("Circuito de tránsito a 500 FT")).toEqual([500, null]);
    expect(caso("Por encontrarse debajo del TMA la HGT MAX en el circuito de tránsito será de 1500 FT excepto que se obtenga el permiso de tránsito")).toEqual([null, 1500]);
    expect(caso("Circuito de tránsito de AD MAX 1500 FT - Tope de zona de tránsito de AD 2000 FT")).toEqual([null, 1500]);
    expect(caso("Los circuitos de tránsito se efectuarán con 1000 FT para tránsito en general, con 2000 FT para tránsito en instrucción")).toEqual([null, null]);
    expect(caso("Los circuitos se efectuarán con 1000 FT de HGT (2650 FT de altitud) para aviones con motor a explosión, con 1500 FT de HGT (3150 FT de altitud) para turbohélices y con 2000 FT de HGT (3650 FT de altitud) para reactores")).toEqual([1000, null]);
    expect(caso("Para efectuar circuito de tránsito por encima de 500 FT de HGT deberá solicitarse autorización a RYD TWR")).toEqual([null, null]);
  });
});

describe("contra lo publicado", () => {
  it("lo del AIP está en su texto, y ningún otro AIP habla del lado sin estar acá", () => {
    for (const [icao, textos] of Object.entries(CIRCUITOS_AIP)) {
      const t = junto(fs.readFileSync(path.join(AIP, `${icao}.txt`), "utf8"));
      for (const x of textos) expect(t).toContain(x.replace(/\.$/, ""));
    }
    const hablan = fs.readdirSync(AIP).filter((f) => /^S[A-Z]{3}\.txt$/.test(f))
      .filter((f) => /circuitos? de tr[aá]nsito[^.]{0,80}(?:por derecha|por izquierda|exclusivamente al)/i.test(junto(fs.readFileSync(path.join(AIP, f), "utf8"))))
      .map((f) => f.slice(0, 4));
    expect(hablan.sort()).toEqual(Object.keys(CIRCUITOS_AIP).sort());
  });
  it("aeródromos conocidos", () => {
    expect(circuitoDe("SATR", "RTA", [["02/20", 7, null], ["10/28", 89.6, null]])).toMatchObject({ lados: { "02": "D", "20": "I", "10": "D", "28": "I" }, fuente: "AIP" });
    expect(circuitoDe("", "GEZ", [["17/35", 160.3, null]])).toMatchObject({ lados: { "17": "D", "35": "I" }, alturaMaxFt: 1500, fuente: "MADHEL" });
    expect(circuitoDe("", "LJN", [["16/34", 150.3, null]])).toMatchObject({ lados: { "16": "I", "34": "I" }, alturaFt: 1000 });
  });
  it("el repo es público: ningún texto lleva un teléfono", () => {
    const col = fs.readFileSync(path.join(process.cwd(), "src", "data", "madhel-fichas.tsv"), "utf8").split("\n").filter((l) => l && !l.startsWith("#")).map((l) => l.split("\t")[5] ?? "");
    expect(col.filter(Boolean).length).toBeGreaterThan(100);
    for (const t of col) expect(t).not.toMatch(/\(0?\d{2,5}\)|\d{4}-\d{4}|\btel/i);
  });
});
