// Rutas del backend falso para «Que la revise mi instructor» (migración 062, `controllers/revisiones.py`), en
// memoria. Arranca con una de ejemplo en `/revisar/demo…` (`TOKEN_DEMO`), con un comentario del instructor.
export const TOKEN_DEMO = "demoRevision0000000000000000000000000000000";
const ahora = () => new Date().toISOString();
const en30 = () => new Date(Date.now() + 30 * 86400000).toISOString();
let n = 1;
const id = () => `00000000-0000-4000-8000-${String(n++).padStart(12, "0")}`;
const tramo = (nm, rumbo, de, kt, gs) => ({ nm, rumbo, magnetico: true, viento_de: de, viento_kt: kt, gs, minutos: (nm / gs) * 60, litros: (nm / gs) * 24 });
const filas = [{
  id: id(), token: TOKEN_DEMO, nombre: "Lucía", version: 1, nota: "Es la nave del jueves. ¿Está bien el corredor?", visto_at: null, visto_por: null, updated_at: ahora(), vence_at: en30(),
  datos: {
    puntos: [{ codigo: "SADM", nombre: "Morón", lat: -34.6763, lon: -58.6428 }, { codigo: "SADF", nombre: "San Fernando", lat: -34.4532, lon: -58.5896 }, { codigo: "SAAK", nombre: "Isla Martín García", lat: -34.1822, lon: -58.2469 }],
    tramos: [tramo(13.6, 19, 40, 12, 84), tramo(23.6, 54, 40, 12, 83)],
    altitud_ft: 1500, salida: "2026-12-31T13:00:00Z", avion_tipo: "Cessna 152", tas_kt: 95, consumo_lph: 24, alternativa: "SADF",
  },
  comentarios: [{ id: id(), autor: "revisor", nombre: "Juan", texto: "Acá te conviene ir por el corredor: a 1.500 ft directo entrás a la CTR.", ancla: "SADM → SADF", lat: -34.605, lon: -58.626, version: 1, resuelto_at: null, created_at: ahora() }],
}];
const publica = ({ id: _i, token: _t, ...r }) => r;
const no = { c: 404, cuerpo: { detail: "Esa revisión no existe o ya venció." } };

export function rutas(req, ruta, j, { perfil }) {
  const m = req.method;
  let x = /^\/api\/publico\/revisiones\/([^/]+)(?:\/(comentarios|visto))?$/.exec(ruta);
  if (x) {
    const r = filas.find((f) => f.token === x[1]);
    if (!r) return no;
    if (x[2] === "comentarios") r.comentarios.push({ id: id(), autor: "revisor", nombre: j.nombre, texto: j.texto, ancla: j.ancla, lat: j.lat, lon: j.lon, version: r.version, resuelto_at: null, created_at: ahora() });
    if (x[2] === "visto") {
      if (j.version !== r.version) return { c: 409, cuerpo: { detail: "Mandaron otra versión mientras la mirabas. Actualizá la página." } };
      Object.assign(r, { visto_at: ahora(), visto_por: j.nombre });
    }
    return { c: x[2] === "comentarios" ? 201 : 200, cuerpo: publica(r) };
  }
  x = /^\/api\/revisiones(?:\/([^/]+)(?:\/comentarios(?:\/([^/]+)\/resuelto)?)?)?$/.exec(ruta);
  if (!x) return undefined;
  if (!x[1]) {
    if (m === "GET") return { c: 200, cuerpo: filas };
    const r = { id: id(), token: `prueba${String(n).padStart(37, "0")}`, nombre: perfil.first_name, version: 1, nota: j.nota, visto_at: null, visto_por: null, updated_at: ahora(), vence_at: en30(), datos: j.datos, comentarios: [] };
    filas.unshift(r);
    return { c: 201, cuerpo: r };
  }
  const r = filas.find((f) => f.id === x[1]);
  if (!r) return no;
  if (x[2]) r.comentarios.find((c) => c.id === x[2]).resuelto_at = j.resuelto ? ahora() : null;
  else if (ruta.endsWith("/comentarios")) r.comentarios.push({ id: id(), autor: "alumno", nombre: r.nombre, texto: j.texto, ancla: j.ancla ?? null, lat: j.lat ?? null, lon: j.lon ?? null, version: r.version, resuelto_at: null, created_at: ahora() });
  else if (m === "PUT") Object.assign(r, { datos: j.datos, nota: j.nota, version: r.version + 1, visto_at: null, visto_por: null, updated_at: ahora(), vence_at: en30() });
  else if (m === "DELETE") { filas.splice(filas.indexOf(r), 1); return { c: 204 }; }
  return { c: 200, cuerpo: r };
}
