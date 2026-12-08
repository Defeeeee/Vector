import type { Flight, Logbook, Profile } from "@/types";
import { AUTORIDADES_CAD } from "@/lib/cad";
import { esAlumno, vuelosDesdeLaPpa } from "@/lib/licencias";
import { fechaDelDorso, vuelosPorCertificante, vuelosSinCertificante, type ConstanciaVuelo, type FirmaCertificante, type SugerenciaCertificante } from "@/lib/firmas-libro";

/**
 * «Firmas del libro» para la app de iOS (Fase 5 del plan 12), ya armado: lo mismo que lee
 * `/dashboard/history/firmas` (tu firma, quienes certifican con sus sellos, las constancias) y
 * los libros para bajar el PDF. Los nombres de los cargos y los vuelos van escritos desde acá
 * (invariante 1): la app no conoce `AUTORIDADES_CAD` ni formatea fechas.
 *
 * El dorso de cada hoja y asignar personas a los vuelos quedan en la web: la app lo dice.
 *
 * Puro: los datos llegan leídos del backend.
 */

export interface SelloApp {
  id: string;
  etiqueta: string;
  cargo: string | null;
  autoridadId: number | null;
  png: string;
}

export interface PersonaApp {
  id: string;
  nombre: string;
  licencia: string | null;
  cargo: string | null;
  autoridadId: number | null;
  /** Si su firma se pone sola en la celda de sus vuelos (migración 048). Sin el dato, sí. */
  automatica: boolean;
  png: string;
  alias: string[];
  /** Cuántos vuelos tiene asignados. */
  vuelos: number;
  sellos: SelloApp[];
}

export interface VueloParaConstancia {
  id: string;
  texto: string;
}

export interface FirmasApp {
  /** El alumno no lleva libro: no hay firmas ni PDF (`lib/licencias.ts`). */
  alumno: boolean;
  /** Tu firma de titular (`firmas_plan_vuelo`), como data URL PNG. */
  titular: string | null;
  personas: PersonaApp[];
  /** Vuelos con el nombre de una persona guardada y sin asociar: se asocian en la web. */
  vuelosParaAsociar: number;
  /** Vuelos (desde la PPA) sin nadie que los certifique. */
  sinCertificante: number;
  constancias: { id: string; vueloId: string; vuelo: string; png: string }[];
  /** Para elegir el vuelo de una constancia: los exámenes primero y después los más nuevos (`Constancias.tsx`). */
  vuelos: VueloParaConstancia[];
  libros: { id: string; nombre: string; principal: boolean }[];
  cargos: { id: number; nombre: string }[];
}

/** Cuántos vuelos se ofrecen para una constancia: en la web es la lista entera en un `<select>`. */
export const TOPE_VUELOS_CONSTANCIA = 300;

export const nombreDeCargo = (id: number | null | undefined): string | null => (id ? AUTORIDADES_CAD.find((a) => a.id === id)?.nombre ?? null : null);

/** "02/11/2026 · SADF SADM · VP", como `Constancias.tsx`. */
export function textoDeVuelo(v: Pick<Flight, "date" | "route" | "purpose">): string {
  return [fechaDelDorso(v.date), v.route, v.purpose].filter(Boolean).join(" · ");
}

export function armarFirmas(d: {
  perfil: Profile | null;
  vuelos: Flight[];
  libros: Logbook[];
  firmas: FirmaCertificante[];
  sugerencias: SugerenciaCertificante[];
  constancias: ConstanciaVuelo[];
  titular: string | null;
}): FirmasApp {
  const libros = d.libros.map((l) => ({ id: l.id, nombre: l.name, principal: l.is_default }));
  const cargos = AUTORIDADES_CAD;
  if (esAlumno(d.perfil?.license_type)) {
    return { alumno: true, titular: null, personas: [], vuelosParaAsociar: 0, sinCertificante: 0, constancias: [], vuelos: [], libros: [], cargos };
  }
  // Los vuelos del PDF: los de desde que rindió la PPA, como la pantalla de la web.
  const vuelos = vuelosDesdeLaPpa(d.vuelos, d.perfil?.fecha_ppa);
  const cuantos = vuelosPorCertificante(vuelos);
  const ordenados = [...vuelos].sort((a, b) => Number(b.purpose === "EXA") - Number(a.purpose === "EXA") || b.date.localeCompare(a.date));
  const porId = new Map(d.vuelos.map((v) => [v.id, v]));

  return {
    alumno: false,
    titular: d.titular,
    personas: d.firmas.map((f) => ({
      id: f.id,
      nombre: f.nombre,
      licencia: f.licencia ?? null,
      cargo: nombreDeCargo(f.autoridad_id),
      autoridadId: f.autoridad_id ?? null,
      automatica: f.automatica !== false,
      png: f.png,
      alias: f.alias ?? [],
      vuelos: cuantos.get(f.id) ?? 0,
      sellos: [...(f.sellos ?? [])]
        .sort((a, b) => (a.orden ?? 0) - (b.orden ?? 0))
        .map((s) => ({ id: s.id, etiqueta: s.etiqueta, cargo: nombreDeCargo(s.autoridad_id), autoridadId: s.autoridad_id ?? null, png: s.png })),
    })),
    vuelosParaAsociar: new Set(d.sugerencias.flatMap((s) => s.vuelo_ids)).size,
    sinCertificante: vuelosSinCertificante(vuelos).length,
    constancias: d.constancias.map((c) => {
      const v = porId.get(c.flight_id);
      return { id: c.id, vueloId: c.flight_id, vuelo: v ? textoDeVuelo(v) : "Vuelo borrado", png: c.png };
    }),
    vuelos: ordenados.slice(0, TOPE_VUELOS_CONSTANCIA).map((v) => ({ id: v.id, texto: textoDeVuelo(v) })),
    libros,
    cargos,
  };
}

/** Un cargo del CAD que existe, o `null`. */
export function cargoValido(v: unknown): number | null {
  const n = Number(v);
  return v !== null && v !== undefined && v !== "" && AUTORIDADES_CAD.some((a) => a.id === n) ? n : null;
}

/** Una imagen que vino de la app: un data URL PNG (lo que devuelve `/api/app/firmas/limpiar`). */
export function esPng(v: unknown): v is string {
  return typeof v === "string" && v.startsWith("data:image/png;base64,") && v.length > 30;
}
