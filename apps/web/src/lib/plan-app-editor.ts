import type { AerodromoForm, FormularioPlan } from "@/lib/formulario-plan";
import { oficinaParaSalida, oficinasCercanas, type OficinaUbicada } from "@/lib/oficinas-aro";

/**
 * El editor del plan de vuelo de la app de iOS (0.10, Federico: «por qué el FPL es web, no me gusta»).
 * La app escribe las casillas en pantallas nativas y manda el formulario entero; acá se completa lo
 * que en la web resuelve el navegador antes de guardar, para que el plan quede igual que si se
 * hubiera escrito en la web:
 *
 * - los aeródromos escritos como código ganan nombre y coordenadas (`CampoAerodromo` los guarda así
 *   al elegirlos de la lista);
 * - sin oficina elegida, la de la salida o la más cercana (`oficinaParaSalida`, lo que propone el
 *   editor de la web).
 *
 * La revisión de las casillas no se repite: es `revisar` de `formulario-plan.ts`, la misma regla.
 */
export interface AerodromoConocido {
  icao: string;
  label: string;
  name: string;
  lat?: number;
  lon?: number;
}

const CAMPOS_AERODROMO = ["salida", "destino", "altn1", "altn2"] as const;

function completarAerodromo(a: AerodromoForm | null, buscar: (codigo: string) => AerodromoConocido | null): AerodromoForm | null {
  if (!a) return null;
  const codigo = (a.codigo ?? "").trim().toUpperCase();
  if (!codigo) return null;
  // Ya elegido de la lista (con nombre y coordenadas), o un LAD con sus coordenadas: no se toca.
  if (a.nombre && a.lat !== undefined && a.lon !== undefined && a.codigo === codigo) return a;
  const ap = buscar(codigo);
  if (!ap) return { ...a, codigo };
  return { codigo: ap.icao, nombre: ap.label || ap.name, lat: ap.lat, lon: ap.lon };
}

export function completarFormularioApp(
  f: FormularioPlan,
  buscar: (codigo: string) => AerodromoConocido | null,
  oficinas: OficinaUbicada[],
): FormularioPlan {
  const r: FormularioPlan = { ...f };
  for (const k of CAMPOS_AERODROMO) r[k] = completarAerodromo(f[k], buscar);
  // Cambiar la salida en la web borra la oficina; acá, si la que quedó no es de la lista, se repone.
  const conocida = oficinas.some((o) => o.oaci === r.oficina);
  if ((!r.oficina || !conocida) && r.salida) r.oficina = oficinaParaSalida(r.salida, oficinas)?.oficina.oaci ?? "";
  return r;
}

/** Las oficinas para el selector: las tres más cercanas a la salida primero, después el resto por nombre. */
export function oficinasParaElegir(f: FormularioPlan, oficinas: OficinaUbicada[]): { oaci: string; nombre: string; cerca: boolean }[] {
  const cerca = f.salida ? oficinasCercanas(f.salida, oficinas).map((c) => c.oficina) : [];
  const resto = oficinas.filter((o) => !cerca.includes(o)).sort((a, b) => a.nombre.localeCompare(b.nombre, "es"));
  return [...cerca.map((o) => ({ oaci: o.oaci, nombre: o.nombre, cerca: true })), ...resto.map((o) => ({ oaci: o.oaci, nombre: o.nombre, cerca: false }))];
}
