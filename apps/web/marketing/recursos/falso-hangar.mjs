// Rutas del backend falso para la app de iOS (plan 12, Fase 5: hangar). Devuelve { c, cuerpo } si la
// ruta es de acá (`cuerpo` puede ser un Buffer con `tipo`), o undefined para que siga el resto.
//
// Lo que el Hangar escribe y el falso general no contestaba: el perfil (PATCH), los packs, los
// documentos (el CMA), agregar y borrar un avión y borrar un libro. Todo en memoria y con datos
// inventados. `HANGAR_INCOMPLETO=1` suma un avión "traído del libro" sin tipo OACI ni categoría
// (migración 059), para ver la banda de los incompletos. Las firmas y la firma de los planes ya
// las contesta `backend-falso.mjs` (`rutaFirmas`, `planesDeVuelo`); `LIBRO=1` siembra un libro.

const hoy = new Date(`${process.env.HOY || "2026-10-06"}T12:00:00Z`);
const dia = (n) => new Date(hoy.getTime() - n * 86400000).toISOString().slice(0, 10);

// Los mismos que trae `/api/dashboard` del falso general, para que el inicio y el Hangar coincidan.
const packs = [
  { id: "p1", user_id: "u1", name: "Pack 10 h · Aeroclub", total_hours: 10, remaining_hours: 6.5, created_at: dia(30), start_date: dia(30), is_active: true, aircraft_ids: ["a1"] },
];
const documentos = [
  { id: "d1", user_id: "u1", kind: "cma", blocking: "bloquea", name: "CMA Clase 2", expiry_date: "2027-05-10", expiry_rule: "fijo" },
  { id: "d2", user_id: "u1", kind: "licencia", blocking: "nada", name: "Licencia PPA", expiry_date: null, expiry_rule: "fijo" },
  { id: "d3", user_id: "u1", kind: "repaso_vuelo", blocking: "bloquea", name: "Repaso de vuelo", expiry_date: "2027-08-20", expiry_rule: "fijo" },
];
let sembrado = false;
let siguiente = 1;
const nuevoId = (pre) => `${pre}${String(siguiente++).padStart(4, "0")}-0000-4000-8000-000000000000`;
const numero = (v) => (typeof v === "number" && Number.isFinite(v) ? v : null);

export function rutas(req, ruta, json, ctx) {
  const { perfil, aviones, vuelos, libros } = ctx;
  if (!sembrado) {
    sembrado = true;
    if (process.env.HANGAR_INCOMPLETO && !aviones.some((a) => a.id === "a9")) {
      aviones.push({ id: "a9", user_id: "u1", registration: "LV-NEW", icao: "", type: "Tecnam P2002", type_acft: "", is_simulator: false, datos_completos: false });
    }
  }
  const metodo = req.method;
  let m;

  // El perfil: el PATCH de `updateProfile` pisa lo que trae.
  if ((m = /^\/api\/profiles\/([^/]+)$/.exec(ruta)) && metodo === "PATCH") {
    if (m[1] !== perfil.id) return { c: 404, cuerpo: { detail: "Perfil no encontrado" } };
    for (const k of ["first_name", "last_name", "license_type", "whatsapp_phone", "licencia_numero", "legajo", "fecha_ppa"]) if (k in json) perfil[k] = json[k];
    return { c: 200, cuerpo: perfil };
  }

  // Los aviones: agregar (POST) y borrar. Editar lo contesta el falso general; acá además se
  // completa el avión cuando trae tipo OACI y categoría, como el backend (migración 059).
  if (ruta === "/api/aircraft" && metodo === "POST") {
    if (!json.registration?.trim()) return { c: 400, cuerpo: { detail: "Falta la matrícula." } };
    if (aviones.some((a) => a.registration === json.registration.toUpperCase())) return { c: 409, cuerpo: { detail: "Ya tenés una aeronave con esa matrícula." } };
    const a = {
      id: nuevoId("a0"), user_id: "u1", registration: json.registration.toUpperCase(), icao: json.icao ?? "", type: json.type ?? "", type_acft: json.type_acft ?? "",
      is_simulator: json.is_simulator === true, cruise_tas_kt: numero(json.cruise_tas_kt), fuel_burn_lph: numero(json.fuel_burn_lph),
      fuel_capacity_l: numero(json.fuel_capacity_l), potencia_hp: numero(json.potencia_hp),
    };
    aviones.push(a);
    return { c: 201, cuerpo: a };
  }
  if ((m = /^\/api\/aircraft\/([^/]+)$/.exec(ruta)) && metodo === "PATCH") {
    const a = aviones.find((x) => x.id === m[1]);
    if (!a) return { c: 404, cuerpo: { detail: "No existe" } };
    Object.assign(a, json);
    if (a.datos_completos === false && a.icao && a.type_acft) a.datos_completos = true;
    return { c: 200, cuerpo: a };
  }
  if ((m = /^\/api\/aircraft\/([^/]+)$/.exec(ruta)) && metodo === "DELETE") {
    const i = aviones.findIndex((x) => x.id === m[1]);
    if (i < 0) return { c: 404, cuerpo: { detail: "No existe" } };
    const usados = vuelos.filter((v) => v.aircraft_id === m[1]).length;
    if (usados) return { c: 409, cuerpo: { detail: `No se puede eliminar: tiene ${usados} vuelos cargados.` } };
    aviones.splice(i, 1);
    for (const p of packs) p.aircraft_ids = p.aircraft_ids.filter((x) => x !== m[1]);
    return { c: 200, cuerpo: { ok: true } };
  }

  // Los packs de horas.
  if (ruta === "/api/flight-packs" && metodo === "GET") return { c: 200, cuerpo: packs };
  if (ruta === "/api/flight-packs" && metodo === "POST") {
    if (!json.name?.trim() || !(json.total_hours > 0)) return { c: 400, cuerpo: { detail: "Faltan el nombre o las horas del pack." } };
    const p = { id: nuevoId("b0"), user_id: "u1", name: json.name.trim(), total_hours: json.total_hours, remaining_hours: json.total_hours, created_at: new Date().toISOString(), start_date: json.start_date ?? new Date().toISOString(), is_active: true, aircraft_ids: json.aircraft_ids ?? [] };
    packs.push(p);
    return { c: 201, cuerpo: p };
  }
  if ((m = /^\/api\/flight-packs\/([^/]+)$/.exec(ruta)) && (metodo === "PATCH" || metodo === "DELETE")) {
    const i = packs.findIndex((x) => x.id === m[1]);
    if (i < 0) return { c: 404, cuerpo: { detail: "Ese pack no existe." } };
    if (metodo === "DELETE") {
      packs.splice(i, 1);
      return { c: 200, cuerpo: { ok: true } };
    }
    const p = packs[i];
    const usadas = p.total_hours - p.remaining_hours;
    Object.assign(p, { name: json.name ?? p.name, total_hours: json.total_hours ?? p.total_hours, aircraft_ids: json.aircraft_ids ?? p.aircraft_ids, is_active: json.is_active ?? p.is_active, start_date: json.start_date ?? p.start_date });
    p.remaining_hours = Math.round((p.total_hours - usadas) * 10) / 10;
    return { c: 200, cuerpo: p };
  }

  // Los documentos (el CMA lo escribe `upsertCmaDocument`).
  if (ruta === "/api/documents" && metodo === "GET") return { c: 200, cuerpo: documentos };
  if (ruta === "/api/documents" && metodo === "POST") {
    const d = { id: nuevoId("d0"), user_id: "u1", blocking: "nada", ...json };
    documentos.push(d);
    return { c: 201, cuerpo: d };
  }
  if ((m = /^\/api\/documents\/([^/]+)$/.exec(ruta)) && metodo === "PATCH") {
    const d = documentos.find((x) => x.id === m[1]);
    if (!d) return { c: 404, cuerpo: { detail: "Ese documento no existe." } };
    Object.assign(d, json);
    return { c: 200, cuerpo: d };
  }

  // Borrar un libro: como el backend, no si todavía tiene vuelos (el falso no asigna vuelos a libros,
  // así que se cuentan los del principal).
  if ((m = /^\/api\/logbooks\/([^/]+)$/.exec(ruta)) && metodo === "DELETE") {
    const i = libros.findIndex((x) => x.id === m[1]);
    if (i < 0) return { c: 404, cuerpo: { detail: "Ese libro no existe." } };
    if (libros[i].is_default && vuelos.length) return { c: 409, cuerpo: { detail: `No se puede borrar: el libro tiene ${vuelos.length} vuelos.` } };
    libros.splice(i, 1);
    return { c: 200, cuerpo: { ok: true } };
  }

  return undefined;
}
