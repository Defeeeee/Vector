import { describe, expect, it } from "vitest";
import fs from "fs";
import path from "path";
import { armarMapa } from "./mapa-datos";
import { armarDatosVuelo } from "./datos-vuelo";
import { rangoEnPies, dependenciasDeRuta, dependenciasEn, type RadioDeAerodromo } from "./firs";
import { avisoDeEspacios } from "./aviso-espacios";
import { aerodromosMasCercanos, type FilaAerodromo } from "./ruta-en-vuelo";
import { proximoPunto, haciaPunto } from "./mapa-ruta";
import { rutaDirectoA, proximoTrasCambio } from "./ruta-en-vuelo";
import { resolverPunto } from "./resolucion-puntos";
import { catalogoServidor } from "./catalogo-servidor";

const mapa = armarMapa();
const datos = armarDatosVuelo(mapa, "test");

describe("datos para volar en la app de iOS", () => {
  it("trae los espacios, las FIR, los corredores y los aeródromos del Mapa", () => {
    expect(datos.espacios.length).toBe(mapa.espacios.length);
    expect(datos.firs.length).toBe(mapa.firs.length);
    expect(datos.corredores.length).toBe(mapa.vfr.corredores.length);
    expect(datos.aerodromos.length).toBe(mapa.aerodromos.length);
  });

  it("los límites verticales llegan ya interpretados, con la misma regla que el Mapa", () => {
    for (const e of datos.espacios) {
      const r = rangoEnPies(e.limites);
      expect(e.pisoFt).toBe(r ? r.piso : null);
      expect(e.techoFt).toBe(r ? r.techo : null);
    }
  });

  it("las reservas son las de la RAAC 91.151 y las cartas, las del Mapa", () => {
    expect(datos.reservaVfr).toEqual({ diurnoMin: 30, nocturnoMin: 45, fuente: "RAAC 91.151(a)" });
    expect(datos.cartas.capas.map((c) => c.id)).toEqual(["inf", "sup", "vfr"]);
  });

  it("los puntos de la ruta: cada radioayuda, fix y aerovía del paquete se ubica como en /api/puntos", () => {
    expect(datos.fixes.length).toBeGreaterThan(900);
    expect(datos.puntosVfr.map((p) => p[0])).toContain("BENAVIDEZ");
    expect(datos.aerodromos.filter((a) => a[8] !== null).length).toBeGreaterThan(500);
    // Ningún punto de una aerovía queda sin ubicar en el teléfono.
    const conocidos = new Set([...datos.aerodromos.flatMap((a) => [a[0], a[1]]), ...datos.radioayudas.map((r) => r[0]), ...datos.fixes.map((f) => f[0])]);
    expect(datos.aerovias.flatMap(([, puntos]) => puntos).filter((p) => !conocidos.has(p) && !resolverPunto(p, {}, catalogoServidor).punto)).toEqual([]);
  });

  it("las pistas van con su rumbo verdadero, y no se inventan", () => {
    const de = (icao: string) => datos.aerodromos.find((a) => a[0] === icao)![10];
    expect(de("SAAN")).toEqual([["13/31", 133.3, 2854], ["4/22", 44, 3937]]);
    expect(datos.aerodromos.filter((a) => a[10].length).length).toBeGreaterThan(400);
    for (const [nombre, rumbo] of datos.aerodromos.flatMap((a) => a[10])) {
      expect(nombre).toMatch(/^\d{1,2}[LRC]?\/\d{1,2}[LRC]?$/);
      expect(rumbo).toBeGreaterThanOrEqual(0);
      expect(rumbo).toBeLessThan(360);
    }
  });

  it("nunca lleva teléfonos ni nada del piloto", () => {
    expect(JSON.stringify(datos)).not.toMatch(/\+54|tel[eé]fono|user_id/i);
  });
});

/**
 * Los casos que la app de iOS tiene que dar igual (`apps/ios/VectorTests/EnVueloTests.swift`), y el
 * paquete que la app trae adentro (`apps/ios/Vector/Recursos/datos-vuelo.json`):
 * con `GENERAR_CASOS_IOS=1` se escriben el paquete y lo que la web contesta para cada caso.
 * **Si cambiás `aviso-espacios.ts`, `dependenciasEn`, `proximoPunto` o `aerodromosMasCercanos`,
 * regenerá y corré los tests de iOS.** Sin la variable no hace nada: los datos del AIP cambian
 * cada martes y no tienen por qué romper este test.
 */
describe.skipIf(!process.env.GENERAR_CASOS_IOS)("casos para la app de iOS", () => {
  it("los escribe", () => {
    const carpeta = path.join(process.cwd(), "..", "ios", "VectorTests");
    // El paquete va en la app (sirve antes de la primera bajada) y los tests lo leen de ahí.
    const recursos = path.join(process.cwd(), "..", "ios", "Vector", "Recursos");
    const posiciones: { lat: number; lon: number; altitudFt: number | null }[] = [
      { lat: -34.453, lon: -58.59, altitudFt: 800 },
      { lat: -34.6, lon: -58.42, altitudFt: 1500 },
      { lat: -36.0, lon: -61.0, altitudFt: 3000 },
      { lat: -31.32, lon: -64.21, altitudFt: 4500 },
      { lat: -38.0, lon: -65.0, altitudFt: 30000 },
      { lat: -34.35, lon: -58.686, altitudFt: 900 },
      { lat: -34.68, lon: -58.64, altitudFt: null },
      { lat: -27.45, lon: -59.05, altitudFt: 2000 },
      { lat: -45.0, lon: -68.0, altitudFt: 5000 },
      { lat: -26.0, lon: -65.0, altitudFt: 8000 },
    ];
    // Una grilla alrededor de Buenos Aires y Córdoba, con rumbos y alturas que cambian.
    for (let i = 0; i < 60; i++) {
      const enCordoba = i % 3 === 0;
      posiciones.push({
        lat: (enCordoba ? -31.6 : -34.9) + ((i * 7) % 11) * 0.07,
        lon: (enCordoba ? -64.6 : -59.1) + ((i * 5) % 13) * 0.075,
        altitudFt: i % 7 === 0 ? null : 500 + ((i * 1300) % 9000),
      });
    }
    const dependencias = posiciones.map((p) => ({
      ...p,
      resultado: dependenciasEn(p, p.altitudFt, mapa.espacios as never, mapa.firs as never, mapa.vfr as never).map((d) => ({
        tipo: d.tipo, donde: d.donde, distintivo: d.distintivo, mhz: d.mhz, nota: d.nota ?? null,
      })),
    }));
    // Con quién hablás a lo largo de una ruta (app 0.13), en tierra y desde el aire.
    const radios = new Map<string, RadioDeAerodromo>();
    for (const [icao, local, , , , controlado, canal, torre] of datos.aerodromos as unknown as [string, string, string, number, number, boolean | null, string[], { distintivo: string; mhz: string[] } | null][]) {
      const r = { controlado, llamada: canal, torre: torre && { distintivo: torre.distintivo, sectores: [{ mhz: torre.mhz }] } } as unknown as RadioDeAerodromo;
      for (const c of [icao, local]) if (c && !radios.has(c)) radios.set(c, r);
    }
    const cambios = [["SADF", "BENAVIDEZ", "SAAK", "SAAG"], ["SADF", "SADM"], ["SADM", "SAZM"], ["SACO", "SAOC"], ["SAAK", "SADF"]].flatMap((r) =>
      [1500, 4500].flatMap((altitudFt) => [false, true].map((desdeElAire) => {
        // Los puntos VFR no están en `/api/puntos`: los ubica el paquete, como en el teléfono.
        const q = r.map((t) => {
          const v = (datos.puntosVfr as unknown as [string, string, number, number][]).find((x) => x[0] === t);
          const x = v ? { codigo: v[0], lat: v[2], lon: v[3] } : resolverPunto(t, {}, catalogoServidor).punto!;
          return { codigo: x.codigo, lat: x.lat, lon: x.lon };
        });
        return {
          puntos: q, altitudFt, desdeElAire,
          resultado: dependenciasDeRuta(q, altitudFt, mapa.espacios as never, mapa.firs as never, radios, desdeElAire, mapa.vfr as never)
            .map((c) => ({ desdeNm: c.desdeNm, tipo: c.dependencia.tipo, distintivo: c.dependencia.distintivo, mhz: c.dependencia.mhz })),
        };
      })),
    );
    const avisos = posiciones.map((p, i) => {
      const l = { ...p, gsKt: 60 + ((i * 17) % 90), trackT: (i * 37) % 360 };
      const a = avisoDeEspacios(l, mapa.espacios as never, mapa.firs as never);
      return {
        lectura: l,
        resultado: a && {
          id: a.espacio.id, distanciaNm: a.distanciaNm, minutos: a.minutos,
          dependencia: a.dependencia, condicionVertical: a.condicionVertical,
        },
      };
    });
    const cercanos = posiciones.slice(0, 10).map((p) => ({
      ...p,
      codigos: aerodromosMasCercanos(p, mapa.aerodromos as unknown as FilaAerodromo[], 6).map((a) => a.codigo),
    }));
    const ruta = [
      { lat: -34.4532, lon: -58.5896 }, { lat: -34.5, lon: -58.9 }, { lat: -34.7, lon: -59.2 }, { lat: -34.6762, lon: -58.6428 },
    ];
    const proximos = [
      { posicion: { lat: -34.4532, lon: -58.5896 }, actual: 0 },
      { posicion: { lat: -34.47, lon: -58.7 }, actual: 0 },
      { posicion: { lat: -34.51, lon: -58.92 }, actual: 1 },
      { posicion: { lat: -34.6, lon: -59.0 }, actual: 1 },
      { posicion: { lat: -34.69, lon: -59.0 }, actual: 2 },
      { posicion: { lat: -34.68, lon: -58.65 }, actual: 3 },
    ].map((c) => {
      const i = proximoPunto(ruta, c.posicion, c.actual);
      return { ...c, resultado: i, hacia: haciaPunto(c.posicion, ruta[i], 95) };
    });
    // Editar la ruta (app 0.11): cómo se ubica cada token, el directo y el próximo tras un cambio.
    const tokens = ["SADF", "FDO", "SADM", "MOR", "BCA", "EZE", "UGIMI", "AKNOS", "SAZM", "MDP", "GEZ", "S34.4091/W58.6847", "CBA", "SIS", "NOEXISTE"];
    const puntos = tokens.map((t) => {
      const p = resolverPunto(t, {}, catalogoServidor).punto;
      return { token: t, resultado: p && { codigo: p.codigo, lat: p.lat, lon: p.lon } };
    });
    const vias = [["PAPIX", "A314", "EZE"], ["UGIMI", "A306", "EZE"], ["EZE", "A306", "UGIMI"], ["ARPAS", "A428", "IMBAK"], ["GUA", "A428", "SIS"], ["SADF", "A428", "SIS"]].map(([desde, via, hasta]) => {
      const p = resolverPunto(via, { desde, hasta }, catalogoServidor).punto;
      return { desde, via, hasta, resultado: p ? (p.tramo ?? []).map((q) => q.codigo) : null };
    });
    const aqui = { lat: -34.55, lon: -58.8 };
    const directos = [
      { tokens: ["SADF", "SADM", "SADF"], destino: "SADF", desde: 1 },
      { tokens: ["SADF", "SADM", "SADF"], destino: "SADM", desde: 1 },
      { tokens: ["SADF", "UGIMI", "SAAK"], destino: "SAAK", desde: 0 },
      { tokens: ["SADF", "SAAK"], destino: "SADM", desde: 1 },
    ].map((c) => ({ ...c, resultado: rutaDirectoA(c.tokens, aqui, c.destino, c.desde) }));
    const trasCambio = [aqui, { lat: -34.68, lon: -59.1 }, { lat: -34.46, lon: -58.6 }, { lat: -36, lon: -60 }].map((posicion) => ({
      posicion, resultado: proximoTrasCambio(ruta, posicion),
    }));
    fs.writeFileSync(path.join(recursos, "datos-vuelo.json"), JSON.stringify(datos));
    fs.writeFileSync(path.join(carpeta, "casos-vuelo.json"), JSON.stringify({ dependencias, cambios, avisos, cercanos, ruta, proximos, puntos, vias, aqui, directos, trasCambio }, null, 1));
    expect(avisos.filter((a) => a.resultado).length).toBeGreaterThan(5);
  });
});
