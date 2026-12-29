/**
 * Las capturas de «Vector, entero» (`marketing/libro/`): la web de producción contra el backend falso,
 * con la demo de Lucía. Nada sale de producción ni le pregunta a ANAC (los hosts de ANAC van bloqueados).
 *
 *   HOY=<hoy> LIBRO=1 ADSB_DEMO=generado node marketing/recursos/backend-falso.mjs
 *   VECTOR_DATOS_DIR=<notams y cartas> ANAC_PROXY=http://127.0.0.1:9 API_URL=http://127.0.0.1:7599/api npx next start -p 3005
 *   node marketing/libro/capturar.mjs            # todas
 *   node marketing/libro/capturar.mjs d-inicio t-volar
 */
import { spawn } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const AQUI = new URL(".", import.meta.url).pathname;
const SALIDA = join(AQUI, "capturas");
const BASE = process.env.BASE || "http://localhost:3005";
const TRACKER = BASE.replace("//localhost", "//tracker.localhost");
const A_LA_VEZ = 2;
const VERSION = /version: "([\d.]+)"/.exec(readFileSync(join(AQUI, "../../src/lib/changelog.ts"), "utf8"))[1];
const esperar = (ms) => new Promise((r) => setTimeout(r, ms));
mkdirSync(SALIDA, { recursive: true });

const ADSB = "00000000-0000-4000-8000-0000000a0b50";
const PLAN = "00000000-0000-4000-8000-0000000000a1";
const CHECK = "00000000-0000-4000-8000-0000000000c1";
const DEMO = "demoRevision0000000000000000000000000000000";
const RUTA = "SADF-SAZV-SAZM";
/** id → [ruta, pasos(p), opciones]. `d-` es la compu (1440 × 900) y `t-` el teléfono (390 × 844). */
const TOMAS = {
  "d-inicio": ["/dashboard"],
  "d-registrar": ["/dashboard/log-flight", llenarVuelo],
  "d-vuelos": ["/dashboard/history"],
  "d-vuelo": [`/dashboard/history?ver=${ADSB}`, (p) => p.esperar(2500)],
  "d-repasar": [`/dashboard/history?ver=${ADSB}`, async (p) => { await p.texto("Repasar"); await p.esperar(4000); await p.rango(0.62); await p.esperar(1500); }],
  "d-resumen": ["/dashboard/summary"],
  "d-resumen-mas": ["/dashboard/summary", async (p) => { await p.bajar(760); await p.esperar(1500); }],
  "d-tu-mapa": ["/dashboard/summary/mapa", async (p) => { await p.bajar(430); await p.esperar(3000); }],
  "d-tu-ano": ["/dashboard/summary/tu-ano", (p) => p.esperar(1500)],
  "d-gastos": ["/dashboard/balance"],
  "d-auditoria": ["/dashboard/history/auditoria"],
  "d-firmas": ["/dashboard/history/firmas", async (p) => { await p.esperar(2000); await p.ev(`(()=>{const e=[...document.querySelectorAll("select")][0];Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,"value").set.call(e,"5");e.dispatchEvent(new Event("change",{bubbles:true}))})()`); await p.esperar(5000); await p.bajar(430); await p.esperar(800); }],
  "d-cad": ["/dashboard/history/cad"],
  "d-mapa": [`/dashboard/mapa?ruta=${RUTA}`, (p) => p.esperar(4000)],
  "d-carta": ["/dashboard/mapa?ruta=SADF-SADM-SADL", async (p) => { await p.rotulo("Capas del mapa"); await p.esperar(4000); }, { capas: ["carta-vfr", "aerodromos"] }],
  "d-carta-ruta": [`/dashboard/mapa?ruta=${RUTA}`, (p) => p.esperar(4500), { capas: ["carta-inf", "aerodromos"] }],
  "d-briefing": [`/dashboard/mapa?ruta=${RUTA}`, async (p) => { await p.esperar(2500); await p.texto("Meteo y NOTAM de la ruta"); await p.esperar(15000); await p.ev(`[...document.querySelectorAll("button")].find((b)=>b.textContent.includes("Meteo y NOTAM de la ruta"))?.scrollIntoView({block:"start"})`); await p.esperar(600); }],
  "d-volar": [`/dashboard/mapa?ruta=${RUTA}`, volar, { geo: true }],
  "d-volar-checklist": [`/dashboard/mapa?ruta=${RUTA}`, async (p) => { await volar(p); await p.exacto("Checklist"); await p.esperar(700); await p.texto("Checklist del avión"); await p.esperar(1800); await p.tildar(5); await p.esperar(700); }, { geo: true }],
  "d-volar-piernera": [`/dashboard/mapa?ruta=${RUTA}`, async (p) => { await volar(p); await p.exacto("Piernera"); await p.esperar(1200); await p.anotar(); await p.esperar(800); }, { geo: true }],
  "d-volar-destino": [`/dashboard/mapa?ruta=${RUTA}`, async (p) => { await volar(p); await p.exacto("Destino"); await p.esperar(7000); }, { geo: true }],
  "d-planilla": [`/dashboard/mapa/planilla?ruta=${RUTA}`, (p) => p.esperar(2500)],
  "d-compartir": ["/dashboard/mapa/compartir"],
  "d-planes": ["/dashboard/plan-de-vuelo"],
  "d-plan": [`/dashboard/plan-de-vuelo/${PLAN}`, (p) => p.esperar(2500)],
  "d-aerodromos": ["/dashboard/airports", (p) => p.esperar(1500)],
  "d-plan-vientos": [`/dashboard/plan-de-vuelo/${PLAN}`, async (p) => { await p.esperar(9000); await p.texto("Ver vientos en altura"); await p.esperar(9000); await p.aLaVista("vientos en altura"); await p.esperar(800); }],
  "d-aerodromo": ["/dashboard/airports?icao=SADF", async (p) => { await p.esperar(5000); await p.aLaVista("meteorología"); await p.esperar(800); }],
  "d-notam": ["/dashboard/airports?icao=SADF", async (p) => { await p.esperar(6000); await p.ev(`(()=>{const e=[...document.querySelectorAll("h2,h3,h4,p,span,div")].find((x)=>x.children.length===0&&/^notam/i.test(x.textContent.trim()));e?.scrollIntoView();scrollBy(0,-110)})()`); await p.esperar(800); }],
  "d-herramientas": ["/dashboard/tools"],
  "d-checklists": ["/dashboard/tools/checklists"],
  "d-peso": ["/dashboard/tools/peso-balanceo?avion=a1&quemado=30", async (p) => { await p.campos([155, 12, 80]); await p.bajar(290); await p.esperar(1200); }],
  "d-red": ["/dashboard/pilotos", (p) => p.esperar(1500)],
  "d-actividad": ["/dashboard/pilotos/actividad"],
  "d-perfil": ["/dashboard/pilotos/martin.planeador"],
  "d-publicar": ["/dashboard/pilotos/publicar"],
  "d-hangar": ["/dashboard/settings"],
  "d-novedades": ["/dashboard/novedades"],
  "d-buscador": ["/dashboard", async (p) => { await p.tecla("k", 4); await p.esperar(900); await p.escribir("san fernando"); await p.esperar(2500); }],
  "d-portada": ["/", (p) => p.esperar(2500), { anonimo: true }],
  "d-guias": ["/guias", null, { anonimo: true }],
  "d-examen": ["/guias/examen-ppa", null, { anonimo: true }],
  "d-guia-hoy": ["/guias/experiencia-reciente", null, { anonimo: true }],
  "d-ingresar": ["/login", (p) => p.esperar(1500), { anonimo: true }],
  "d-seguir": ["/seguir/tokenPlanVolando00000000000000002", (p) => p.esperar(4000), { anonimo: true }],
  "d-revisar": [`/revisar/${DEMO}`, (p) => p.esperar(4000), { anonimo: true }],
  "d-tracker": [`${TRACKER}/`, (p) => p.esperar(3000)],
  "t-inicio": ["/dashboard"],
  "t-registrar": ["/dashboard/log-flight", llenarVuelo],
  "t-vuelos": ["/dashboard/history"],
  "t-resumen": ["/dashboard/summary"],
  "t-mapa": [`/dashboard/mapa?ruta=${RUTA}`, async (p) => { await p.esperar(3000); await p.rotulo("Plegar la tarjeta"); await p.esperar(3000); }],
  "t-volar": [`/dashboard/mapa?ruta=${RUTA}`, volar, { geo: true }],
  "t-aerodromo": ["/dashboard/airports?icao=SADF", async (p) => { await p.esperar(5000); await p.aLaVista("meteorología"); await p.esperar(800); }],
  "t-plan": [`/dashboard/plan-de-vuelo/${PLAN}`, (p) => p.esperar(2000)],
  "t-checklist": [`/dashboard/tools/checklists/${CHECK}`, async (p) => { await p.tildar(5); await p.esperar(700); await p.bajar(230); await p.esperar(700); }],
  "t-red": ["/dashboard/pilotos", (p) => p.esperar(1500)],
  "t-tu-ano": ["/dashboard/summary/tu-ano", (p) => p.esperar(1500)],
  "t-tu-mapa": ["/dashboard/summary/mapa", (p) => p.esperar(2500)],
  "t-seguir": ["/seguir/tokenPlanVolando00000000000000002", (p) => p.esperar(4000), { anonimo: true }],
  "t-tracker": [`${TRACKER}/`, (p) => p.esperar(3000)],
  "t-hangar": ["/dashboard/settings"],
  "t-perfil": ["/u/lucia.vuela?vista=publica"],
};

/** Un vuelo cargado: San Fernando a La Plata, con sus horarios. */
async function llenarVuelo(p) {
  await p.ev(`(()=>{
    const S=(e,v)=>{Object.getOwnPropertyDescriptor(e.tagName==="SELECT"?HTMLSelectElement.prototype:HTMLInputElement.prototype,"value").set.call(e,v);e.dispatchEvent(new Event(e.tagName==="SELECT"?"change":"input",{bubbles:true}))};
    const v=(e)=>e.offsetParent!==null;
    const t=[...document.querySelectorAll('input[type=time]')].filter(v); if(t[0])S(t[0],"13:05"); if(t[1])S(t[1],"14:35");
    const a=[...document.querySelectorAll("select")].filter(v).find((s)=>[...s.options].some((o)=>o.value==="a1")); if(a)S(a,"a1");
    [...document.querySelectorAll("button")].filter(v).find((b)=>b.textContent.trim()==="LV-ABC")?.click();
    [...document.querySelectorAll("button")].filter(v).find((b)=>b.textContent.trim()==="Travesía")?.click();
  })()`);
  await p.esperar(600);
  for (const [marca, icao] of [["SADM", "SADF"], ["SAEZ", "SADL"]]) {
    await p.ev(`[...document.querySelectorAll('input[placeholder="${marca}"]')].find((e)=>e.offsetParent!==null)?.focus()`);
    await p.escribir(icao);
    await p.esperar(1200);
    await p.tecla("Enter");
    await p.esperar(400);
  }
  if (await p.texto("Seleccionar aeronave")) {
    await p.esperar(500);
    await p.ev(`[...document.querySelectorAll('[role=option] button')].filter((e)=>e.offsetParent).find((e)=>e.textContent.includes("LV-ABC"))?.click()`);
  }
  await p.ev("document.activeElement?.blur();scrollTo(0,0)");
  await p.esperar(900);
}

/** Prende «Volar» y pone al avión en el primer tramo, a 3.500 ft y 95 kt. */
async function volar(p) {
  await p.esperar(3500);
  await p.rotulo("Plegar la tarjeta");
  await p.esperar(800);
  await p.ev(`document.querySelector('[title^="Seguir la ruta"]')?.click()`);
  await p.esperar(2000);
  for (let i = 0; i < 14; i++) {
    if (i >= 5 && !(await p.ev("/buscando el gps|esperando el gps/i.test(document.body.innerText)"))) break;
    const f = 0.13 + Math.min(i, 5) * 0.0025;
    await p.cdp("Emulation.setGeolocationOverride", { latitude: -34.4532 - f * 2.7822, longitude: -58.5896 + f * 1.5604, accuracy: 5, altitude: 1067, altitudeAccuracy: 5, heading: 155, speed: 49 });
    await p.esperar(1100);
  }
  await p.esperar(2500);
}

// `PUERTO` permite correr varios a la vez, cada uno con su Chrome y sus tomas.
const puerto = Number(process.env.PUERTO || 9377);
const chrome = spawn("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", [
  "--headless=new", `--remote-debugging-port=${puerto}`, `--user-data-dir=${join(tmpdir(), `vector-libro-${process.pid}`)}`,
  "--hide-scrollbars", "--mute-audio", "--no-first-run", "--disable-background-timer-throttling", "--disable-renderer-backgrounding",
  "--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "about:blank",
], { stdio: "ignore" });
let version;
for (let i = 0; i < 60 && !version; i++) { await esperar(250); version = await fetch(`http://127.0.0.1:${puerto}/json/version`).then((r) => r.json()).catch(() => null); }
const ws = new WebSocket(version.webSocketDebuggerUrl);
await new Promise((r) => ws.addEventListener("open", r, { once: true }));
let n = 0;
const pendientes = new Map();
ws.addEventListener("message", (e) => { const m = JSON.parse(e.data); const f = pendientes.get(m.id); if (f) { pendientes.delete(m.id); f(m); } });
const mandar = (method, params = {}, sessionId) => new Promise((si, no) => {
  const id = ++n;
  const reloj = setTimeout(() => { pendientes.delete(id); no(new Error(`${method}: sin respuesta`)); }, 40000);
  pendientes.set(id, (m) => { clearTimeout(reloj); if (m.error) no(new Error(`${method}: ${m.error.message}`)); else si(m.result); });
  ws.send(JSON.stringify({ id, method, params, sessionId }));
});

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
const JWT = `${b64({ alg: "HS256", typ: "JWT" })}.${b64({ sub: "u1", exp: Math.floor(Date.now() / 1000) + 86400 })}.firma-falsa`;

async function tomar(id) {
  const [ruta, pasos, op = {}] = TOMAS[id];
  const tel = id.startsWith("t-");
  const { browserContextId } = await mandar("Target.createBrowserContext").catch(() => ({}));
  if (!browserContextId) { console.log("✗", id, "Chrome no contesta"); process.exitCode = 1; return; }
  const { targetId } = await mandar("Target.createTarget", { url: "about:blank", browserContextId });
  const { sessionId } = await mandar("Target.attachToTarget", { targetId, flatten: true });
  const cdp = (m, x) => mandar(m, x, sessionId);
  const ev = async (expression) => {
    const r = await cdp("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text);
    return r.result.value;
  };
  const p = {
    cdp, ev, esperar,
    texto: (t) => ev(`(()=>{const e=[...document.querySelectorAll('button,a')].find(x=>x.textContent.trim().toLowerCase().includes(${JSON.stringify(t.toLowerCase())}));e?.click();return !!e})()`),
    rotulo: (t) => ev(`(()=>{const e=document.querySelector('[aria-label=${JSON.stringify(t)}]');e?.click();return !!e})()`),
    rango: (f) => ev(`(()=>{const e=document.querySelector('input[type=range]');if(!e)return false;const v=+e.min+(+e.max-+e.min)*${f};Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,v);e.dispatchEvent(new Event('input',{bubbles:true}));return true})()`),
    tildar: async (n) => { for (let i = 0; i < n; i++) { await ev(`[...document.querySelectorAll('li button,[role=dialog] button')].filter(x=>/^\\d+\\./.test(x.textContent.trim())&&x.offsetParent)[${i}]?.click()`); await esperar(180); } },
    exacto: (t) => ev(`(()=>{const e=[...document.querySelectorAll('button')].find(x=>x.textContent.trim().toLowerCase()===${JSON.stringify(t.toLowerCase())}&&x.offsetParent);e?.click();return !!e})()`),
    bajar: (px) => ev(`(()=>{const c=[document.scrollingElement,...document.querySelectorAll('main,main *,div')].find(e=>e.scrollHeight>e.clientHeight+50&&(e===document.scrollingElement?getComputedStyle(document.body).overflowY!=='hidden':/auto|scroll/.test(getComputedStyle(e).overflowY)));c.scrollTo({top:${px},behavior:'instant'});return c.tagName+c.scrollTop})()`),
    aLaVista: (t) => ev(`(()=>{const e=[...document.querySelectorAll('h1,h2,h3,h4,p,span,div')].find(x=>x.children.length===0&&x.textContent.trim().toLowerCase()===${JSON.stringify(t)});e?.scrollIntoView();scrollBy(0,-${tel ? 130 : 110});return !!e})()`),
    campos: (vs) => ev(`(()=>{const c=[...document.querySelectorAll('main input')].filter(e=>e.offsetParent);${JSON.stringify(vs)}.forEach((v,i)=>{Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(c[i],String(v));c[i].dispatchEvent(new Event('input',{bubbles:true}))})})()`),
    // Unas anotaciones a mano en la piernera, con el mouse: un renglón de letra corrida y un viento.
    anotar: async () => {
      const r = await ev(`(()=>{const c=[...document.querySelectorAll('canvas')].filter(e=>e.offsetParent).sort((a,b)=>b.offsetWidth*b.offsetHeight-a.offsetWidth*a.offsetHeight)[0];if(!c)return null;const r=c.getBoundingClientRect();return [r.x,r.y,r.width,r.height]})()`);
      if (!r) return;
      const [x, y, w] = r;
      for (const [k, largo] of [[0, 0.62], [1, 0.45], [2, 0.7]]) {
        const y0 = y + 46 + k * 48;
        await cdp("Input.dispatchMouseEvent", { type: "mousePressed", x: x + 24, y: y0, button: "left", buttons: 1, clickCount: 1 });
        for (let i = 1; i <= 60; i++) await cdp("Input.dispatchMouseEvent", { type: "mouseMoved", x: x + 24 + (w * largo * i) / 60, y: y0 + 9 * Math.sin(i * 1.15 + k) * (0.5 + 0.5 * Math.sin(i * 0.37 + k * 2)), button: "left", buttons: 1 });
        await cdp("Input.dispatchMouseEvent", { type: "mouseReleased", x: x + 24 + w * largo, y: y0, button: "left", clickCount: 1 });
      }
    },
    escribir: (text) => cdp("Input.insertText", { text }),
    tecla: async (key, modifiers = 0) => { for (const type of ["keyDown", "keyUp"]) await cdp("Input.dispatchKeyEvent", { type, key, ...(key === "Enter" ? { code: "Enter", windowsVirtualKeyCode: 13, text: type === "keyDown" ? "\r" : undefined } : { code: `Key${key.toUpperCase()}`, windowsVirtualKeyCode: key.toUpperCase().charCodeAt(0) }), modifiers }); },
  };
  try {
    await cdp("Network.enable");
    await cdp("Network.setBlockedURLs", { urls: ["*anac.gob.ar*", "*anac.gov.ar*", "*facebook*"] });
    await cdp("Network.setBypassServiceWorker", { bypass: true });
    if (!op.anonimo) for (const url of [BASE, TRACKER]) for (const [name, value] of [["session_token", JWT], ["vector_alta2", "u1"]]) await cdp("Network.setCookie", { name, value, url });
    await cdp("Emulation.setDeviceMetricsOverride", { width: tel ? 390 : 1440, height: tel ? 844 : 900, deviceScaleFactor: tel ? 3 : 2, mobile: tel });
    if (tel) await cdp("Emulation.setUserAgentOverride", { userAgent: "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36" });
    await cdp("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: "dark" }] });
    if (op.geo) {
      await mandar("Browser.grantPermissions", { permissions: ["geolocation"], origin: BASE, browserContextId });
      await cdp("Emulation.setGeolocationOverride", { latitude: -34.4532, longitude: -58.5896, accuracy: 5 });
    }
    await cdp("Page.enable");
    await cdp("Page.addScriptToEvaluateOnNewDocument", { source: `try{localStorage.setItem('vector_dismissed_changelog_v${VERSION}','true');${op.capas ? `localStorage.setItem('vector-mapa-capas',${JSON.stringify(JSON.stringify({ version: 2, visibles: op.capas, opacidad: 1 }))});` : ""}}catch{}` });
    await cdp("Page.navigate", { url: ruta.startsWith("http") ? ruta : BASE + ruta });
    for (let i = 0; i < 40; i++) { await esperar(250); if (await ev("document.readyState==='complete'").catch(() => false)) break; }
    await esperar(2500);
    if (pasos) await pasos(p);
    await ev("document.fonts.ready.then(()=>{document.querySelectorAll('*').forEach(e=>{e.style.caretColor='transparent'});return true})");
    const { data } = await cdp("Page.captureScreenshot", { format: "jpeg", quality: 93 });
    writeFileSync(join(SALIDA, `${id}.jpg`), Buffer.from(data, "base64"));
    console.log("✓", id);
  } catch (e) {
    console.log("✗", id, e.message.split("\n")[0]);
    process.exitCode = 1;
  } finally {
    await mandar("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
  }
}

const pedidas = process.argv.slice(2);
const cola = Object.keys(TOMAS).filter((id) => !pedidas.length || pedidas.includes(id));
await Promise.all(Array.from({ length: A_LA_VEZ }, async () => { while (cola.length) await tomar(cola.shift()); }));
ws.close();
chrome.kill();
