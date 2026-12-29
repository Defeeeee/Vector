// Rutas del backend falso para la app de iOS (plan 12, Fase 5: red). Devuelve { c, cuerpo } si la
// ruta es de acá (`cuerpo` puede ser un Buffer con `tipo`), o undefined para que siga el resto.
//
// La red de Lucía, en memoria y con pilotos inventados: el feed, los perfiles, buscar, seguir, aplaudir,
// comentar, publicar con fotos (multipart, `ctx.bruto`), la Actividad y las solicitudes. Lo de Vector
// Tracker (`/seguidores`, `/seguimientos/activos`) ya lo contesta `backend-falso.mjs`.
//
// Como el real: nada de `user_id` hacia afuera, los pilotos van por su @, el chip del vuelo es una
// copia sin matrícula y las horas de un perfil privado que no seguís vienen en `null`.
import { readFileSync } from "node:fs";

const PUBLIC = new URL("../../public/", import.meta.url).pathname;
const YO = "lucia.vuela";
const ahora = () => Date.now();
const iso = (ms) => new Date(ms).toISOString();
// Con `HOY=AAAA-MM-DD` (las capturas del PDF), los vuelos publicados se corren a esos días.
const diaAntes = (n, fija) => (process.env.HOY ? iso(Date.parse(`${process.env.HOY}T12:00:00Z`) - n * 86400e3).slice(0, 10) : fija);
const hace = (min) => iso(ahora() - min * 60e3);

const pilotos = new Map(
  [
    { handle: YO, nombre_visible: "Lucía Ferrari", licencia: "PPA", visibilidad: "publico", bio: "Volando los fines de semana en San Fernando.", horas: { total: 87.4, pic: 41.2, travesia: 18.5, noche: 2.1, instrumentos: 0.8 } },
    { handle: "martin.planeador", nombre_visible: "Martín Sosa", licencia: "PCA", visibilidad: "publico", bio: "Instructor de vuelo los sábados.", horas: { total: 412.6, pic: 298.3, travesia: 120.4, noche: 14.2, instrumentos: 22.5 } },
    { handle: "sofi.pa11", nombre_visible: "Sofía Ríos", licencia: "PPA", visibilidad: "privado", bio: null, horas: { total: 64.0, pic: 30.1, travesia: 9.8, noche: 0, instrumentos: 0 } },
    { handle: "jose.instructor", nombre_visible: "José Paredes", licencia: "INV", visibilidad: "publico", bio: "Escuela de vuelo, Morón.", horas: { total: 2310.5, pic: 2100.0, travesia: 640.2, noche: 180.4, instrumentos: 210.9 } },
    { handle: "carla.vuela", nombre_visible: "Carla Méndez", licencia: "Alumno piloto", visibilidad: "privado", bio: null, horas: { total: 12.3, pic: 2.0, travesia: 0, noche: 0, instrumentos: 0 } },
  ].map((p) => [p.handle, { ...p, avatar_url: null }]),
);
// Qué hace Lucía con cada uno: "siguiendo", "pendiente" (pidió) o nada. Y quién la sigue a ella.
const sigoA = new Map([["martin.planeador", "siguiendo"], ["jose.instructor", "siguiendo"]]);
const meSiguen = new Set(["martin.planeador", "sofi.pa11"]);
const solicitudes = new Set(["carla.vuela"]);
const bloqueados = new Set();
let vistaActividad = ahora() - 2 * 3600e3;

const fotosGuardadas = new Map(); // id → { bytes, tipo }
let contador = 0;
const nuevoId = () => `e${String(++contador).padStart(7, "0")}-0000-4000-8000-${String(Date.now()).slice(-12).padStart(12, "0")}`;
fotosGuardadas.set("carta", { archivo: "landing/carta-noche.webp", tipo: "image/webp", ancho: 2400, alto: 1377 });
fotosGuardadas.set("carta-vertical", { archivo: "landing/carta-noche-vertical.webp", tipo: "image/webp", ancho: 900, alto: 1452 });

const autorDe = (h) => {
  const p = pilotos.get(h);
  return { handle: h, nombre_visible: p.nombre_visible, licencia: p.licencia, avatar_url: p.avatar_url };
};

const publicaciones = [
  { id: "e0000001-0000-4000-8000-000000000001", autor: "martin.planeador", texto: "Travesía a Rosario con viento de frente todo el camino. Valió la pena.",
    vuelo: { ruta: "SADF → SAAR", duracion: 1.6, aeronave: "Cessna 172", fecha: diaAntes(2, "2026-10-04") }, fotos: ["carta"], aplausos: new Set(["jose.instructor"]), creada: ahora() - 50 * 60e3 },
  { id: "e0000001-0000-4000-8000-000000000002", autor: YO, texto: "¡Primera travesía solo! Gracias a todos los que me acompañaron en el camino.",
    vuelo: { ruta: "SADF → SADL", duracion: 0.9, aeronave: "Cessna 152", fecha: diaAntes(5, "2026-10-01") }, fotos: [], aplausos: new Set(["martin.planeador", "sofi.pa11"]), creada: ahora() - 26 * 3600e3 },
  { id: "e0000001-0000-4000-8000-000000000003", autor: "jose.instructor", texto: "Recordatorio para los alumnos: revisen el NOTAM de la pista 02 antes de salir.",
    vuelo: null, fotos: ["carta-vertical"], aplausos: new Set(), creada: ahora() - 4 * 86400e3 },
];
const comentarios = [
  { id: "e0000002-0000-4000-8000-000000000001", publicacion: "e0000001-0000-4000-8000-000000000002", autor: "martin.planeador", texto: "¡Felicitaciones! El primero no se olvida.", creada: ahora() - 25 * 3600e3 },
  { id: "e0000002-0000-4000-8000-000000000002", publicacion: "e0000001-0000-4000-8000-000000000001", autor: YO, texto: "¿A qué altura fuiste?", creada: ahora() - 40 * 60e3 },
];

const relacionCon = (h) => (h === YO ? "propio" : bloqueados.has(h) ? "bloqueado" : sigoA.get(h) ?? "ninguna");
const puedoVer = (h) => h === YO || pilotos.get(h).visibilidad === "publico" || relacionCon(h) === "siguiendo";

function resumenDe(h) {
  const p = pilotos.get(h);
  return { handle: h, nombre_visible: p.nombre_visible, licencia: p.licencia, visibilidad: p.visibilidad, relacion: relacionCon(h), avatar_url: p.avatar_url };
}

function publicoDe(h) {
  const p = pilotos.get(h);
  const seguidores = h === YO ? meSiguen.size : [...sigoA.entries()].filter(([x, r]) => x === h && r === "siguiendo").length + 3;
  const siguiendo = h === YO ? [...sigoA.values()].filter((r) => r === "siguiendo").length : meSiguen.has(h) ? 4 : 3;
  return { ...resumenDe(h), bio: p.bio, seguidores, siguiendo, horas: puedoVer(h) && !bloqueados.has(h) ? p.horas : null };
}

function fotoUrl(ctx, id) {
  return `http://${ctx.cabeceras.host ?? "127.0.0.1:7599"}/api/falso-red/fotos/${id}`;
}

function publicacionDe(p, ctx) {
  return {
    id: p.id,
    autor: autorDe(p.autor),
    texto: p.texto,
    vuelo: p.vuelo,
    fotos: p.fotos.map((f) => ({ url: fotoUrl(ctx, f), ancho: fotosGuardadas.get(f).ancho, alto: fotosGuardadas.get(f).alto })),
    aplausos: p.aplausos.size,
    aplaudida: p.aplausos.has(YO),
    comentarios: comentarios.filter((c) => c.publicacion === p.id).length,
    es_mia: p.autor === YO,
    created_at: iso(p.creada),
  };
}

function pagina(lista, antes, ctx) {
  const ordenadas = lista.sort((a, b) => b.creada - a.creada).filter((p) => !antes || p.creada < Date.parse(antes));
  const tramo = ordenadas.slice(0, 15);
  return { publicaciones: tramo.map((p) => publicacionDe(p, ctx)), siguiente: ordenadas.length > 15 ? iso(tramo[tramo.length - 1].creada) : null };
}

/** Los campos de un multipart: { nombre → { valor (string) | bytes, tipo } }. Alcanza para lo que manda la app. */
function multipart(bruto, cabeceras) {
  const m = /boundary=(?:"([^"]+)"|([^;]+))/i.exec(cabeceras["content-type"] ?? "");
  if (!m) return {};
  const limite = Buffer.from(`--${m[1] ?? m[2]}`);
  const campos = {};
  let desde = bruto.indexOf(limite);
  while (desde !== -1) {
    const inicio = desde + limite.length + 2;
    const fin = bruto.indexOf(limite, inicio);
    if (fin === -1) break;
    const parte = bruto.subarray(inicio, fin - 2);
    const corte = parte.indexOf("\r\n\r\n");
    if (corte !== -1) {
      const encabezado = parte.subarray(0, corte).toString();
      const nombre = /name="([^"]+)"/.exec(encabezado)?.[1];
      const tipo = /content-type:\s*([^\r\n]+)/i.exec(encabezado)?.[1];
      const cuerpo = parte.subarray(corte + 4);
      if (nombre) campos[nombre] = tipo ? { bytes: Buffer.from(cuerpo), tipo } : { valor: cuerpo.toString() };
    }
    desde = fin;
  }
  return campos;
}

/** Ancho y alto de un JPEG o PNG, para la proporción de la foto. Si no se entiende, cuadrada. */
function medidas(b) {
  if (b[0] === 0x89 && b[1] === 0x50) return { ancho: b.readUInt32BE(16), alto: b.readUInt32BE(20) };
  let i = 2;
  while (b[0] === 0xff && b[1] === 0xd8 && i < b.length - 9) {
    if (b[i] !== 0xff) break;
    const marca = b[i + 1];
    const largo = b.readUInt16BE(i + 2);
    if (marca >= 0xc0 && marca <= 0xc3) return { ancho: b.readUInt16BE(i + 7), alto: b.readUInt16BE(i + 5) };
    i += 2 + largo;
  }
  return { ancho: 1, alto: 1 };
}

export function rutas(req, ruta, json, ctx) {
  const hay = (c, cuerpo, tipo) => ({ c, cuerpo, tipo });
  const url = new URL(req.url, "http://x");
  const metodo = req.method;
  let m;

  if ((m = ruta.match(/^\/api\/falso-red\/fotos\/([^/]+)$/))) {
    const f = fotosGuardadas.get(m[1]);
    if (!f) return hay(404, { detail: "No existe" });
    return hay(200, f.bytes ?? readFileSync(PUBLIC + f.archivo), f.tipo);
  }

  if (ruta === "/api/social/resumen") {
    const nuevos = eventos().filter((e) => e.nuevo).length;
    return hay(200, { handle: YO, avatar_url: null, solicitudes_pendientes: solicitudes.size, actividad_nueva: nuevos });
  }
  if (ruta === "/api/perfil-publico" && metodo === "GET") {
    const p = pilotos.get(YO);
    return hay(200, { perfil: { handle: YO, nombre_visible: p.nombre_visible, licencia: p.licencia, bio: p.bio, visibilidad: p.visibilidad, avatar_url: null } });
  }

  // El feed: lo de quienes sigo y lo mío.
  if (ruta === "/api/red/feed") {
    const lista = publicaciones.filter((p) => p.autor === YO || sigoA.get(p.autor) === "siguiendo");
    return hay(200, pagina(lista, url.searchParams.get("antes"), ctx));
  }

  if ((m = ruta.match(/^\/api\/publico\/pilotos\/([^/]+)(\/publicaciones)?$/))) {
    const h = decodeURIComponent(m[1]).toLowerCase();
    if (!pilotos.has(h)) return hay(404, { detail: "Ese piloto no existe." });
    if (!m[2]) return hay(200, publicoDe(h));
    if (!puedoVer(h)) return hay(200, { publicaciones: [], siguiente: null });
    return hay(200, pagina(publicaciones.filter((p) => p.autor === h), url.searchParams.get("antes"), ctx));
  }

  if (ruta === "/api/pilotos" && metodo === "GET") {
    const q = (url.searchParams.get("q") ?? "").trim().toLowerCase().replace(/^@/, "");
    if (q.length < 2) return hay(200, []);
    const sinTildes = (s) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
    return hay(200, [...pilotos.keys()].filter((h) => h !== YO && (h.includes(q) || sinTildes(pilotos.get(h).nombre_visible).includes(sinTildes(q)))).slice(0, 20).map(resumenDe));
  }

  if ((m = ruta.match(/^\/api\/pilotos\/([^/]+)\/(seguir|bloqueo)$/))) {
    const h = decodeURIComponent(m[1]).toLowerCase();
    if (!pilotos.has(h) || h === YO) return hay(404, { detail: "Ese piloto no existe." });
    if (m[2] === "seguir" && metodo === "POST") {
      if (bloqueados.has(h)) return hay(400, { detail: "Primero desbloquealo." });
      sigoA.set(h, pilotos.get(h).visibilidad === "publico" ? "siguiendo" : "pendiente");
    } else if (m[2] === "seguir" && metodo === "DELETE") sigoA.delete(h);
    else if (m[2] === "bloqueo" && metodo === "POST") { bloqueados.add(h); sigoA.delete(h); meSiguen.delete(h); }
    else if (m[2] === "bloqueo" && metodo === "DELETE") bloqueados.delete(h);
    return hay(200, { relacion: relacionCon(h) });
  }

  // Publicar: texto y hasta cuatro fotos (`foto_0`…`foto_3`), como el real.
  if (ruta === "/api/publicaciones" && metodo === "POST") {
    const campos = multipart(ctx.bruto, ctx.cabeceras);
    const texto = campos.texto?.valor?.trim() || null;
    const fotos = [0, 1, 2, 3].map((i) => campos[`foto_${i}`]).filter((f) => f?.bytes);
    if (!texto && fotos.length === 0) return hay(400, { detail: "Prendé al menos un dato del vuelo, o sumá texto o una foto." });
    if (texto && texto.length > 1000) return hay(400, { detail: "El texto puede tener como mucho 1000 caracteres." });
    const ids = fotos.map((f) => {
      const id = nuevoId();
      fotosGuardadas.set(id, { bytes: f.bytes, tipo: f.tipo, ...medidas(f.bytes) });
      return id;
    });
    const p = { id: nuevoId(), autor: YO, texto, vuelo: null, fotos: ids, aplausos: new Set(), creada: ahora() };
    publicaciones.push(p);
    return hay(201, publicacionDe(p, ctx));
  }

  if ((m = ruta.match(/^\/api\/publicaciones\/([^/]+)(\/aplauso|\/comentarios)?$/)) && m[1] !== "comentarios") {
    const p = publicaciones.find((x) => x.id === m[1]);
    if (!p) return hay(404, { detail: "Esa publicación ya no está." });
    if (!m[2] && metodo === "DELETE") {
      if (p.autor !== YO) return hay(403, { detail: "No es tuya." });
      publicaciones.splice(publicaciones.indexOf(p), 1);
      return hay(200, { ok: true });
    }
    if (m[2] === "/aplauso") {
      if (metodo === "POST") p.aplausos.add(YO);
      if (metodo === "DELETE") p.aplausos.delete(YO);
      return hay(200, { aplausos: p.aplausos.size, aplaudida: p.aplausos.has(YO) });
    }
    if (m[2] === "/comentarios" && metodo === "POST") {
      const texto = String(json.texto ?? "").trim();
      if (!texto) return hay(400, { detail: "Escribí algo." });
      if (texto.length > 500) return hay(400, { detail: "El comentario puede tener como mucho 500 caracteres." });
      const c = { id: nuevoId(), publicacion: p.id, autor: YO, texto, creada: ahora() };
      comentarios.push(c);
      return hay(201, comentarioDe(c));
    }
  }
  if ((m = ruta.match(/^\/api\/publicaciones\/comentarios\/([^/]+)$/)) && metodo === "DELETE") {
    const c = comentarios.find((x) => x.id === m[1]);
    if (!c) return hay(404, { detail: "Ese comentario ya no está." });
    comentarios.splice(comentarios.indexOf(c), 1);
    return hay(200, { ok: true });
  }
  if ((m = ruta.match(/^\/api\/publico\/publicaciones\/([^/]+)\/comentarios$/))) {
    return hay(200, comentarios.filter((c) => c.publicacion === m[1]).sort((a, b) => a.creada - b.creada).map(comentarioDe));
  }

  // La Actividad y las solicitudes.
  if (ruta === "/api/red/actividad" && metodo === "GET") return hay(200, { eventos: eventos() });
  if (ruta === "/api/red/actividad/vista" && metodo === "POST") {
    vistaActividad = ahora();
    return hay(200, { ok: true });
  }
  if (ruta === "/api/social/solicitudes" && metodo === "GET") return hay(200, [...solicitudes].map(resumenDe));
  if ((m = ruta.match(/^\/api\/social\/solicitudes\/([^/]+)(\/aceptar)?$/))) {
    const h = decodeURIComponent(m[1]).toLowerCase();
    if (!solicitudes.has(h)) return hay(404, { detail: "Esa solicitud ya no está." });
    solicitudes.delete(h);
    if (m[2] && metodo === "POST") meSiguen.add(h);
    return hay(200, { ok: true });
  }

  return undefined;
}

function comentarioDe(c) {
  const p = publicaciones.find((x) => x.id === c.publicacion);
  return { id: c.id, autor: autorDe(c.autor), texto: c.texto, created_at: iso(c.creada), puede_borrar: c.autor === YO || p?.autor === YO };
}

function eventos() {
  const lista = [
    { tipo: "aplauso", piloto: autorDe("martin.planeador"), created_at: hace(30), texto: "¡Primera travesía solo! Gracias a todos los…" },
    { tipo: "comentario", piloto: autorDe("martin.planeador"), created_at: hace(25 * 60), texto: "¡Felicitaciones! El primero no se olvida." },
    { tipo: "seguidor", piloto: autorDe("sofi.pa11"), created_at: hace(3 * 86400 / 60) },
    ...[...solicitudes].map((h) => ({ tipo: "solicitud", piloto: autorDe(h), created_at: hace(90) })),
  ];
  return lista.map((e) => ({ ...e, nuevo: Date.parse(e.created_at) > vistaActividad }));
}
