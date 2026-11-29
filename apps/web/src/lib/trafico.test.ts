import { describe, expect, it } from "vitest";
import { rotuloTrafico, traficoCerca, type FotoTrafico } from "./trafico";

const ahora = Date.parse("2026-11-29T20:00:30Z");
const foto: FotoTrafico = {
  t: "2026-11-29T20:00:20Z",
  ac: [
    { hex: "e0abcd", r: "LV-S114", lat: -34.45, lon: -58.6, alt: 2500, gs: 90, track: 45 },
    { hex: "e0aaaa", r: "LV-ABC", lat: -34.5, lon: -58.6, alt: 1500, gs: 95, track: 0 },
    { hex: "e0bbbb", r: "LV-GND", lat: -34.46, lon: -58.6, alt: "ground", gs: 5 },
    { hex: "e0cccc", vuelo: "ARG1234", lat: -34.0, lon: -58.6, alt: 9000, gs: 250 },
    { hex: "e0dddd", lat: -34.48, lon: -58.62, alt: null, gs: null },
  ],
};

describe("el tráfico cercano", () => {
  it("cerca, sin el propio, sin los que están en tierra, ordenado por distancia", () => {
    const t = traficoCerca(foto, -34.5, -58.6, ahora, "LVABC");
    expect(t.estado).toBe("ok");
    expect(t.edadS).toBe(10);
    expect(t.aviones.map((a) => a.hex)).toEqual(["e0dddd", "e0abcd"]);
  });
  it("una foto vieja no se muestra", () => {
    expect(traficoCerca(foto, -34.5, -58.6, ahora + 120_000).estado).toBe("viejo");
    expect(traficoCerca(null, -34.5, -58.6, ahora).estado).toBe("sin-datos");
  });
  it("el rótulo: matrícula o indicativo, y la altitud en cientos de pies", () => {
    const t = traficoCerca(foto, -34.5, -58.6, ahora, null, 40);
    expect(rotuloTrafico(t.aviones.find((a) => a.hex === "e0abcd")!)).toBe("LV-S114 · 025");
    expect(rotuloTrafico(t.aviones.find((a) => a.hex === "e0cccc")!)).toBe("ARG1234 · 090");
    expect(rotuloTrafico(t.aviones.find((a) => a.hex === "e0dddd")!)).toBe("E0DDDD");
  });
});
