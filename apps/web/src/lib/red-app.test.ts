import { describe, expect, it } from "vitest";
import {
  achicarRecorrido,
  botonSeguir,
  compartidoApp,
  eventoApp,
  perfilApp,
  publicacionApp,
  seguidorApp,
  vueloApp,
} from "./red-app";
import { activosDeRespuesta } from "./seguimientos-activos";
import type { EventoActividad, PilotoPublico, Publicacion } from "@/types";

const autor = { handle: "lucia.vuela", nombre_visible: "Lucía Ferrari", licencia: "PPA", avatar_url: null };

describe("publicacionApp", () => {
  const base: Publicacion = {
    id: "p1",
    autor,
    texto: "Primera travesía",
    fotos: [{ url: "https://x/foto.webp", ancho: 1600, alto: 1200 }],
    vuelo: {
      ruta: "SADF → SAAR",
      duracion: 1.25,
      aeronave: "Cessna 152",
      fecha: "2026-09-12",
      fecha_texto: "12 sep 2026",
      puntos_mapa: [
        { codigo: "SADF", label: "San Fernando", lat: -34.45, lon: -58.59 },
        { codigo: "SAAR", label: "Rosario", lat: -32.9, lon: -60.78 },
      ],
    },
    aplausos: 3,
    aplaudida: true,
    comentarios: 1,
    es_mia: false,
    created_at: "2026-09-12T15:00:00Z",
    fecha_texto: "hace 5 min",
    fecha_titulo: "12 sep 2026, 12:00",
  };

  it("pasa la fecha escrita del server y arma el chip en una línea", () => {
    const p = publicacionApp(base);
    expect(p.fecha).toBe("hace 5 min");
    expect(p.autor.iniciales).toBe("LF");
    expect(p.vuelo?.ruta).toBe("SADF → SAAR");
    expect(p.vuelo?.datos).toBe("1.3 h · Cessna 152 · 12 sep 2026");
    expect(p.vuelo?.puntos.map((x) => x.codigo)).toEqual(["SADF", "SAAR"]);
  });

  it("nunca lleva la matrícula ni un user_id (invariante 14)", () => {
    const crudo = { ...base, vuelo: { ...base.vuelo, matricula: "LV-ABC" }, user_id: "u1", autor: { ...autor, user_id: "u1" } };
    const texto = JSON.stringify(publicacionApp(crudo as unknown as Publicacion));
    expect(texto).not.toContain("LV-ABC");
    expect(texto).not.toContain("user_id");
    expect(texto).not.toContain("u1");
  });

  it("sin datos del vuelo no hay chip", () => {
    expect(vueloApp({ ruta: null })).toBeNull();
    expect(vueloApp(null)).toBeNull();
  });
});

describe("achicarRecorrido", () => {
  it("deja como mucho el tope, con el primero y el último, sin la altura", () => {
    const p = Array.from({ length: 1000 }, (_, i) => [i, -i, 3000] as [number, number, number]);
    const r = achicarRecorrido(p, 200);
    expect(r).toHaveLength(200);
    expect(r[0]).toEqual([0, -0]);
    expect(r[199]).toEqual([999, -999]);
    expect(r[0]).toHaveLength(2);
  });
  it("uno corto queda entero", () => {
    expect(achicarRecorrido([[1, 2, 3]])).toEqual([[1, 2]]);
    expect(achicarRecorrido(undefined)).toEqual([]);
  });
});

describe("botonSeguir", () => {
  it("dice lo mismo que la web según la relación y la privacidad", () => {
    expect(botonSeguir("ninguna", "publico", "ana", true)?.texto).toBe("Seguir");
    expect(botonSeguir("ninguna", "privado", "ana", true)?.texto).toBe("Pedir para seguir");
    expect(botonSeguir("pendiente", "privado", "ana", true)).toMatchObject({ texto: "Solicitud enviada", accion: "dejar-de-seguir", confirmar: null });
    expect(botonSeguir("siguiendo", "publico", "ana", true)).toMatchObject({ accion: "dejar-de-seguir", confirmar: "¿Dejar de seguir a @ana?" });
    expect(botonSeguir("bloqueado", "publico", "ana", true)?.accion).toBe("desbloquear");
  });
  it("sin botón para uno mismo o sin @ propio", () => {
    expect(botonSeguir("propio", "publico", "ana", true)).toBeNull();
    expect(botonSeguir("ninguna", "publico", "ana", false)).toBeNull();
  });
});

describe("perfilApp", () => {
  const piloto: PilotoPublico = {
    handle: "ana",
    nombre_visible: "Ana",
    visibilidad: "privado",
    relacion: "ninguna",
    seguidores: 4,
    siguiendo: 2,
    horas: null,
  };
  it("horas en null no es cero: dice por qué no se ven (invariante 2)", () => {
    const p = perfilApp(piloto, true, "https://vectoraero.ar/u/ana");
    expect(p.horas).toBeNull();
    expect(p.privado?.mensaje).toContain("Seguí a @ana");
    expect(perfilApp({ ...piloto, relacion: "pendiente" }, true, "").privado?.mensaje).toContain("pendiente");
  });
  it("con horas no hay aviso de privado", () => {
    const p = perfilApp({ ...piloto, horas: { total: 120.5, pic: 80, travesia: 30, noche: 2, instrumentos: 1 } }, true, "");
    expect(p.privado).toBeNull();
    expect(p.horas?.total).toBe(120.5);
  });
});

describe("eventoApp", () => {
  const e = (tipo: EventoActividad["tipo"], texto?: string): EventoActividad => ({
    tipo,
    piloto: autor,
    created_at: "2026-09-12T15:00:00Z",
    nuevo: true,
    texto,
    fecha_texto: "ayer",
  });
  it("usa las frases de la web y cita sólo comentarios y aplausos", () => {
    expect(eventoApp(e("seguidor", "x"))).toMatchObject({ frase: "empezó a seguirte.", cita: null, fecha: "ayer", nuevo: true });
    expect(eventoApp(e("comentario", "¡Qué lindo!")).cita).toBe("¡Qué lindo!");
    expect(eventoApp(e("aplauso", "Primera travesía")).frase).toBe("aplaudió tu publicación.");
    expect(eventoApp(e("solicitud")).frase).toBe("te pidió seguirte.");
  });
});

describe("tracker", () => {
  it("un seguidor pendiente lleva su link y cuándo vence; uno vencido, no", () => {
    const pendiente = seguidorApp({ id: "1", apodo: "Papá", vinculado: false, nombre: null, link: "https://t/invitacion/x", vencida: false, venceTexto: "22/11" });
    expect(pendiente).toMatchObject({ rotulo: "Papá", estado: "Todavía no entró", link: "https://t/invitacion/x", vence: "Vence el 22/11" });
    const vencida = seguidorApp({ id: "2", apodo: null, vinculado: false, nombre: null, link: "https://t/invitacion/y", vencida: true, venceTexto: "01/11" });
    expect(vencida).toMatchObject({ rotulo: "Invitación sin nombre", estado: "El link venció", link: null, vence: null });
    expect(seguidorApp({ id: "3", apodo: null, vinculado: true, nombre: "Ana", link: null, vencida: false, venceTexto: null }).estado).toBe("Ana entró");
  });

  it("un vuelo compartido baja con el trayecto, la salida y las vistas escritas", () => {
    const [s] = activosDeRespuesta([
      {
        id: "c1",
        token: "t".repeat(32),
        ruta: "SADF SAAR",
        puntos: [[-34.45, -58.59, "SADF", "San Fernando"], [-32.9, -60.78, "SAAR", "Rosario"]],
        salida_prevista: "2026-10-06T16:30:00Z",
        vence_at: "2026-10-06T20:00:00Z",
        plan_id: null,
        ruta_orientativa: true,
        mirando_ahora: 1,
        vistos_total: 2,
        seguidor_ids: ["f1"],
        ahora: "2026-10-06T15:00:00Z",
        avion_tipo: "Cessna 152",
      },
    ]);
    const c = compartidoApp(s, "https://tracker.vectoraero.ar/seguir/ttt", "2026-10-06T15:00:00Z");
    expect(c).toMatchObject({ trayecto: "SADF → SAAR", origen: "Sin plan", asignados: ["f1"], avionTipo: "Cessna 152" });
    expect(c.salida).toBe("Sale a las 13:30 (16:30Z)");
    expect(c.vistas).toContain("1 te está mirando ahora");
  });
});
