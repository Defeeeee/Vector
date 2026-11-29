import { describe, expect, it } from "vitest";
import { corrimientoRotado, leerCronometros, reloj, SIN_CRONOMETROS } from "./cronometros";

describe("reloj", () => {
  it("minutos y segundos, y horas desde la hora", () => {
    expect(reloj(0)).toBe("0:00");
    expect(reloj(65_000)).toBe("1:05");
    expect(reloj(3_845_000)).toBe("1:04:05");
    expect(reloj(-5000)).toBe("0:00");
  });
});

describe("lo guardado", () => {
  const ahora = Date.UTC(2026, 10, 29, 15);
  it("se lee lo de hoy", () => {
    expect(leerCronometros(JSON.stringify({ tramoDesde: ahora - 60_000, tanqueDesde: null }), ahora)).toEqual({ tramoDesde: ahora - 60_000, tanqueDesde: null });
  });
  it("lo de otro día, del futuro o roto no vale", () => {
    expect(leerCronometros(JSON.stringify({ tramoDesde: ahora - 13 * 3_600_000, tanqueDesde: ahora + 1000 }), ahora)).toEqual(SIN_CRONOMETROS);
    expect(leerCronometros("no", ahora)).toEqual(SIN_CRONOMETROS);
    expect(leerCronometros(null, ahora)).toEqual(SIN_CRONOMETROS);
  });
});

describe("el corrimiento del avión con el mapa rotado", () => {
  const cerca = (a: number, b: number) => expect(Math.abs(a - b)).toBeLessThan(1e-9);
  it("sin rotar, es el mismo vector", () => {
    const c = corrimientoRotado(100, 50, 0);
    cerca(c.x, 100);
    cerca(c.y, 50);
  });
  it("sólo para abajo es lo que hacía la 3.16.0 (bajar·sen θ, bajar·cos θ)", () => {
    const c = corrimientoRotado(0, 80, 30);
    cerca(c.x, 80 * Math.sin(Math.PI / 6));
    cerca(c.y, 80 * Math.cos(Math.PI / 6));
  });
  it("rotado 90°, la derecha de la pantalla es el sur del mapa", () => {
    const c = corrimientoRotado(100, 0, 90);
    cerca(c.x, 0);
    cerca(c.y, -100);
  });
});
