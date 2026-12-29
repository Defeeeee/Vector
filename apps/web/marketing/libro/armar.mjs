/**
 * Arma "Vector, entero": HTML de hojas 16:9 → PDF con Chrome.
 *   node marketing/libro/armar.mjs            (deja salida/vector-entero.pdf y salida/index.html)
 * Las pantallas salen de capturas/ (ver capturar.mjs y capturar-ios.sh); no van al repo.
 */
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import sharp from "sharp";
import { CAPITULOS, PAGINAS } from "./paginas.mjs";

const AQUI = dirname(fileURLToPath(import.meta.url));
const WEB = join(AQUI, "../..");
const SAL = join(AQUI, "salida");
mkdirSync(join(SAL, "img"), { recursive: true });
const VERSION = JSON.parse(readFileSync(join(WEB, "package.json"), "utf8")).version;
const { ZONAS } = new Function(readFileSync(join(AQUI, "../mapa-app/datos.js"), "utf8").replace(/export /g, "") + ";return {ZONAS}")();

// ── Imágenes: cada una al tamaño en que se ve, al doble ──
const pedidas = new Map();
function img(id, ancho) {
  const src = ["jpg", "png"].map((e) => join(AQUI, "capturas", `${id}.${e}`)).find(existsSync);
  if (!src) throw new Error(`Falta la captura ${id}`);
  const px = Math.max(pedidas.get(id)?.px ?? 0, Math.round(ancho * 1.8));
  pedidas.set(id, { src, px });
  return `img/${id}.jpg`;
}
const svg = (n) => readFileSync(join(WEB, "public/marca", n), "utf8").replace(/<\?xml[^>]*>/, "");
const fuente = (n) => `data:font/woff2;base64,${readFileSync(join(WEB, "src/app/fonts", n)).toString("base64")}`;
const foto = (n) => `data:image/webp;base64,${readFileSync(join(WEB, "public/landing", n)).toString("base64")}`;

const lista = (l) => (l ? `<ul>${l.map((x) => `<li>${x}</li>`).join("")}</ul>` : "");
const citas = (c) => (c ? `<div class="citas">${c.map((x) => `<p>${x}</p>`).join("")}</div>` : "");
const texto = (p) => `<h2>${p.titulo}</h2><p class="t">${p.texto}</p>${citas(p.citas)}${lista(p.lista)}`;
const pantalla = (id, w, cls = "") => `<img class="pant ${cls}" style="width:${w}px" src="${img(id, w)}">`;
const tel = (id, w, est = "") => `<div class="tel${id[0] === "i" ? " ios" : ""}" style="width:${w}px;${est}"><img src="${img(id, w)}"></div>`;

const cuerpo = {
  portada: () => `<div class="fondo" style="background-image:url(${foto("carta-noche.webp")})"></div><div class="velo-portada"></div>
    <div class="portada"><div class="marca">${svg("logo-horizontal-color.svg")}</div>
    <h1>Vector,<br><b>entero.</b></h1><p>Todas las pantallas y todo lo que hace.</p></div>
    <div class="pie-portada">Bitácora de vuelo · Argentina · Versión ${VERSION} · Diciembre de 2026</div>`,
  momentos: (p) => `<div class="momentos"><div class="txt"><h2>${p.titulo}</h2><p class="t">${p.texto}</p></div>
    ${p.momentos.map((m, i) => `<div class="mom" style="margin-top:${[90, 40, 90][i]}px">${tel(m.img, 284)}<h3>${m.t}</h3><p>${m.d}</p></div>`).join("")}</div>`,
  cifras: (p) => `<div class="cifras"><h2>${p.titulo}</h2><div class="g">${p.cifras.map(([n, d]) => `<div><b>${n}</b><span>${d}</span></div>`).join("")}</div></div>`,
  ruta: (p) => {
    const xy = [[150, 640], [330, 470], [520, 560], [720, 350], [920, 450], [1110, 270], [1290, 390], [1460, 210]];
    return `<div class="ruta"><h2>${p.titulo}</h2><svg viewBox="0 0 1600 900"><polyline points="${xy.map((c) => c.join()).join(" ")}" fill="none" stroke="#38bdf8" stroke-width="3"/>
      ${xy.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="10" fill="#0b0d10" stroke="#e8edf2" stroke-width="3"/>`).join("")}</svg>
      ${CAPITULOS.map((c, i) => `<a href="#cap-${c.id}" style="left:${xy[i][0] - 70}px;top:${xy[i][1] + (i % 2 ? -92 : 28)}px"><b>${c.nombre}</b><span>${paginaDe(c.id)}</span></a>`).join("")}
      <a class="fin" href="#indice"><b>Todo, uno por uno</b><span>${PAGINAS.findIndex((x) => x.tipo === "indice") + 1}</span></a></div>`;
  },
  capitulo: (p) => `<div class="cap"><div class="txt"><h1>${p.titulo}</h1><p class="t">${p.texto}</p>${lista(p.lista)}</div>${pantalla(p.img, p.ancho ?? 1330, "sang")}</div>`,
  "capitulo-ios": (p) => `<div class="cap capios"><div class="txt"><h1>${p.titulo}</h1><p class="t">${p.texto}</p></div>
    <div class="ipad" style="left:830px;top:84px;width:600px"><img src="${img(p.tableta, 600)}"></div>${tel(p.telefono, 262, "position:absolute;left:660px;top:276px")}</div>`,
  grande: (p) => `<div class="grande"><div class="txt">${texto(p)}</div><div class="im">${pantalla(p.img, p.tel ? 930 : 1010)}${p.tel ? tel(p.tel, 232, "position:absolute;right:-34px;bottom:-58px") : ""}</div></div>`,
  sangrada: (p) => `<div class="sangrada"><div class="txt">${texto(p)}</div>${p.ancla === "der" ? `<div class="der"><img src="${img(p.img, 1220)}"></div>` : pantalla(p.img, p.ancho ?? 1220, p.ancho ? "sang entera" : "sang")}</div>`,
  doble: (p) => `<div class="doble"><div class="txt"><h2>${p.titulo}</h2><p class="t">${p.texto}</p></div><div class="im">${p.imgs.map((i) => pantalla(i, 704)).join("")}</div></div>`,
  trio: (p) => `<div class="trio"><h2>${p.titulo}</h2><div class="g">${p.items.map((i) => `<div>${(img(i.img, 720), pantalla(i.img, 452))}<h3>${i.t}</h3><p>${i.d}</p></div>`).join("")}</div></div>`,
  mosaico: (p) => `<div class="mosaico"><div class="txt"><h2>${p.titulo}</h2><p class="t">${p.texto}</p></div><div class="im">${pantalla(p.img, 860)}</div><div class="ts">${p.tels.map((t, i) => tel(t, 246, `margin-top:${i ? 0 : 56}px`)).join("")}</div></div>`,
  telefonos: (p) => `<div class="telefonos"><div class="txt">${texto(p)}</div><div class="ts">${p.tels.map((t, i) => tel(t, p.tels.length > 2 ? 288 : 326, `margin-top:${p.tels.length > 2 ? [44, 0, 44][i] : [0, 50][i]}px`)).join("")}</div></div>`,
  tableta: (p) => `<div class="tableta"><div class="txt"><h2>${p.titulo}</h2><p class="t">${p.texto}</p><dl>${p.grupos.map(([a, b]) => `<dt>${a}</dt><dd>${b}</dd>`).join("")}</dl></div>
    <div class="ipad" style="left:1000px;top:76px;width:500px"><img src="${img(p.img, 500)}"></div>${tel(p.tel, 250, "position:absolute;left:830px;top:290px")}</div>`,
  solo: (p) => `<div class="tabla"><div class="txt"><h2>${p.titulo}</h2><p class="t">Lo que trabaja solo, sin que nadie abra la app.</p></div><div class="filas">${ZONAS.find((z) => z.id === "solo").paradas.map((x) => `<div><b>${x[1]}</b><span>${x[3]}</span></div>`).join("")}</div></div>`,
  fuentes: (p) => `<div class="tabla"><div class="txt"><h2>${p.titulo}</h2><p class="t">Los servicios y las fuentes con los que habla Vector.</p></div><div class="filas dos">${ZONAS.find((z) => z.id === "afuera").paradas.filter((x) => !["Meta", "Resend", "Avisos push"].includes(x[1])).map((x) => `<div><b>${x[1]}</b><span>${x[3]}</span></div>`).join("")}</div></div>`,
  reglas: (p) => `<div class="reglas"><h2>${p.titulo}</h2><div class="g">${p.reglas.map(([a, b]) => `<div><h3>${a}</h3><p>${b}</p></div>`).join("")}</div></div>`,
  indice: (p) => `<div class="indice"><h2>${p.titulo}</h2><div class="cols"></div></div>`,
  cierre: () => `<div class="fondo" style="background-image:url(${foto("carta-noche.webp")})"></div><div class="velo-cierre"></div><div class="cierre"><div class="iso">${svg("isotipo-color.svg")}</div><h1>Buenos vuelos.</h1><p>vectoraero.ar</p>
    <small>Las pantallas de este libro son de la aplicación real, con datos de demostración: Lucía Ferrari, sus vuelos y sus aviones no existen. La meteorología y los NOTAM son del 29 de diciembre de 2026: ni ellos ni las cartas de estas páginas sirven para volar. Mapas: © colaboradores de OpenStreetMap y Apple Maps. Cartas y espacios aéreos: AIP Argentina, ANAC. Viento: Open-Meteo. Recorridos: ADS-B.</small></div>`,
};
const paginaDe = (id) => PAGINAS.findIndex((p) => p.cap === id) + 1;

/** El pie: la ruta de los capítulos, con el avión donde vas. */
function pie(p, i) {
  if (!p.cap) return "";
  const k = CAPITULOS.findIndex((c) => c.id === p.cap);
  const del = PAGINAS.map((x, j) => [x, j]).filter(([x]) => x.cap === p.cap).map(([, j]) => j);
  const av = k + del.indexOf(i) / del.length, W = 1060, paso = W / CAPITULOS.length, x = av * paso;
  return `<footer><svg width="${W}" height="26" viewBox="-10 0 ${W + 20} 26"><path d="M0 13H${W}" stroke="#2a323b" stroke-width="2"/><path d="M0 13H${x}" stroke="#38bdf8" stroke-width="2"/>
    ${CAPITULOS.map((c, j) => `<circle cx="${j * paso}" cy="13" r="4" fill="${j <= k ? "#38bdf8" : "#2a323b"}"/>`).join("")}
    <g transform="translate(${x + 6} 13) rotate(45) scale(.62)"><path d="M0-15 10 12 0 6-10 12Z" fill="#e8edf2"/></g></svg>
    <span class="nota">${p.nota ?? ""}</span><span class="n">${CAPITULOS[k].nombre}<b>${i + 1}</b></span></footer>`;
}

const entradas = ZONAS.filter((z) => !["api", "datos", "afuera", "servidor", "solo"].includes(z.id)).map((z) => ({ n: z.nombre, p: z.paradas.map((x) => [x[1], x[3]]) }));

const css = `
@font-face{font-family:J;src:url(${fuente("plus-jakarta-sans-latin-wght-normal.woff2")});font-weight:200 800}
@font-face{font-family:M;src:url(${fuente("ibm-plex-mono-latin-500-normal.woff2")});font-weight:500}
@page{size:1600px 900px;margin:0}*{box-sizing:border-box;margin:0;padding:0}
html{-webkit-print-color-adjust:exact;print-color-adjust:exact}
body{font-family:J;color:#e8edf2;background:#0b0d10;font-size:21px;line-height:1.5;width:1600px}
section{position:relative;width:1600px;height:900px;overflow:hidden;background:#0b0d10;break-after:page;break-inside:avoid}
section:last-of-type{break-after:auto}
a{color:inherit;text-decoration:none}
h1{font-weight:700;letter-spacing:-.045em;line-height:.98}h2{font-weight:700;font-size:52px;line-height:1.08;letter-spacing:-.035em;text-wrap:balance}
h3{font-weight:700;font-size:25px;letter-spacing:-.02em;line-height:1.2}
.t{color:#aeb9c4;margin-top:22px;text-wrap:pretty}
ul{list-style:none;margin-top:28px}li{padding:11px 0;border-top:1px solid #232a32;font-size:18.5px;line-height:1.35}
.pant{display:block;border-radius:14px;border:1px solid #29313a}
.sang{position:absolute;border-radius:16px 0 0 0;border-right:0;border-bottom:0}
.tel{border:7px solid #20262d;border-radius:42px;overflow:hidden;background:#0b0d10;flex:none}.tel img{display:block;width:100%}
.ipad{position:absolute;border:11px solid #20262d;border-radius:32px;overflow:hidden;background:#0b0d10}.ipad img{display:block;width:100%}
.fondo{position:absolute;inset:0;background-size:cover;background-position:center}
.velo-portada{position:absolute;inset:0;background:linear-gradient(90deg,#0b0d10 8%,rgba(11,13,16,.72) 48%,rgba(11,13,16,.1))}
.portada{position:absolute;left:110px;top:92px}.portada .marca svg{height:54px;width:auto;display:block}
.portada h1{font-size:190px;margin-top:150px}.portada h1 b{color:#38bdf8;font-weight:700}.portada p{font-size:32px;margin-top:38px;color:#c9d2db}
.pie-portada{position:absolute;left:110px;right:110px;bottom:64px;display:flex;justify-content:space-between;font-size:19px;color:#aeb9c4}
.momentos{display:flex;gap:44px;padding:0 90px}.momentos .txt{width:430px;padding-top:210px;margin-right:14px}
.mom{width:284px}.mom h3{margin-top:22px}.mom p{font-size:18px;color:#aeb9c4;line-height:1.4;margin-top:6px}
.cifras{padding:92px 110px}.cifras h2{font-size:60px}.cifras .g{display:grid;grid-template-columns:repeat(3,1fr);gap:56px 70px;margin-top:80px}
.cifras b{display:block;font-size:124px;letter-spacing:-.05em;line-height:1;color:#38bdf8;font-weight:700}.cifras span{display:block;margin-top:16px;color:#c9d2db;max-width:330px;line-height:1.4}
.ruta h2{position:absolute;left:110px;top:92px;font-size:60px}.ruta svg{position:absolute;inset:0}.ruta a{position:absolute;width:210px}.ruta a b{display:block;font-size:27px;letter-spacing:-.02em}
.ruta a span{font-family:M;color:#38bdf8;font-size:19px}.ruta a.fin{left:110px;top:790px;width:auto;display:flex;gap:18px;align-items:baseline}
.cap .txt{position:absolute;left:90px;top:112px;width:480px}.cap h1{font-size:100px}.cap .t{font-size:24px;margin-top:30px}.cap li{font-size:20px}.cap .sang{left:650px;top:112px}
.capios h1{font-size:104px}
.grande .txt{position:absolute;left:90px;top:96px;width:396px}.grande h2{font-size:46px}.grande .im{position:absolute;right:${64}px;top:96px}
.sangrada .txt{position:absolute;left:90px;top:112px;width:400px}.sangrada h2{font-size:48px}.sangrada .sang{left:560px;top:112px}
.der{position:absolute;left:560px;right:0;top:112px;bottom:0;overflow:hidden;border-radius:16px 0 0 0}.der img{position:absolute;right:0;top:0;width:1220px}
.entera{border-radius:14px;border:1px solid #29313a}
.citas{margin-top:26px}.citas p{color:#38bdf8;font-size:20px;line-height:1.35;padding:6px 0}
.doble .txt{position:absolute;left:90px;right:90px;top:84px;display:grid;grid-template-columns:560px 1fr;gap:80px;align-items:start}.doble .t{margin-top:6px;max-width:720px}
.doble .im{position:absolute;left:90px;top:280px;display:flex;gap:12px}.doble .pant{height:510px;object-fit:cover;object-position:left top}
.trio{padding:84px 90px}.trio .g{display:flex;gap:32px;margin-top:48px}.trio .pant{height:440px;object-fit:cover;object-position:left top}.trio h3{margin-top:28px}.trio p{color:#aeb9c4;margin-top:8px;font-size:20px;max-width:430px}
.mosaico .txt{position:absolute;left:90px;top:84px;width:860px;display:grid;grid-template-columns:360px 1fr;gap:44px}.mosaico h2{font-size:42px}.mosaico .t{margin-top:2px;font-size:19.5px}
.mosaico .im{position:absolute;left:90px;top:286px}.mosaico .ts{position:absolute;left:986px;top:108px;display:flex;gap:26px}
.telefonos .txt{position:absolute;left:90px;top:112px;width:420px}.telefonos .ts{position:absolute;right:90px;top:92px;display:flex;gap:28px}
.tableta .txt{position:absolute;left:90px;top:112px;width:640px}dl{margin-top:34px}dt{font-weight:700;font-size:23px;border-top:1px solid #232a32;padding-top:18px}dd{color:#aeb9c4;padding:4px 0 20px;font-size:19px}
.tabla .txt{position:absolute;left:90px;top:112px;width:360px}.filas{position:absolute;left:530px;right:90px;top:104px}.filas div{display:grid;grid-template-columns:270px 1fr;gap:24px;border-top:1px solid #232a32;padding:15px 0;font-size:18.5px;line-height:1.35}
.filas span{color:#aeb9c4}.filas.dos{columns:2;column-gap:44px}.filas.dos div{display:block;break-inside:avoid;padding:12px 0 13px}.filas.dos b,.filas.dos span{display:block}
.reglas{padding:92px 90px}.reglas h2{font-size:64px}.reglas .g{display:grid;grid-template-columns:repeat(3,1fr);gap:64px 60px;margin-top:90px}.reglas h3{font-size:34px}.reglas p{color:#aeb9c4;margin-top:14px;max-width:390px}
.indice{padding:64px 90px}.indice h2{font-size:40px}.cols{display:grid;grid-template-columns:repeat(3,1fr);gap:0 44px;margin-top:26px}.col{height:670px;overflow:hidden}
.col h4{color:#38bdf8;font-size:19px;font-weight:700;padding:4px 0 8px}.col div+h4{padding-top:18px}.col div{border-top:1px solid #1f262d;padding:7px 0 8px;font-size:14.5px;line-height:1.36;color:#aeb9c4}.col div b{color:#e8edf2;font-size:15.5px;display:block}
.velo-cierre{position:absolute;inset:0;background:rgba(11,13,16,.78)}.cierre{position:absolute;left:110px;top:150px;right:110px}.cierre .iso svg{height:110px;width:auto}.cierre h1{font-size:150px;margin-top:44px}.cierre p{font-size:36px;color:#38bdf8;margin-top:30px;font-weight:600}
.cierre small{display:block;font-size:16px;line-height:1.55;color:#aeb9c4;max-width:980px;margin-top:96px}
footer{position:absolute;left:0;right:0;bottom:0;height:62px;padding:0 90px;display:flex;align-items:center;background:#0b0d10;font-size:15px;color:#8d99a5}
footer .nota{font-size:12.5px;color:#7d8995;position:absolute;right:300px;max-width:0;white-space:nowrap;display:none}
footer .n{margin-left:auto;display:flex;gap:18px;align-items:baseline}footer .n b{font-family:M;font-weight:500;color:#e8edf2;font-size:18px}
.credito{position:absolute;right:90px;top:34px;font-size:13px;color:#7d8995}`;

const hojas = PAGINAS.map((p, i) => {
  const primera = p.cap && paginaDe(p.cap) === i + 1;
  return `<section ${primera ? `id="cap-${p.cap}"` : p.tipo === "indice" ? 'id="indice"' : ""} data-n="${i + 1}" class="s-${p.tipo}">${cuerpo[p.tipo](p)}${p.nota ? `<div class="credito">${p.nota}</div>` : ""}${pie(p, i)}</section>`;
}).join("\n");

// El índice se reparte en columnas midiendo, y agrega las hojas que hagan falta.
const reparto = `
const E=${JSON.stringify(entradas)};let s=document.querySelector('.s-indice');const molde=s.cloneNode(true);let cols=s.querySelector('.cols'),c;
const nuevaCol=()=>{if(cols.children.length===3){const n=molde.cloneNode(true);n.removeAttribute('id');n.querySelector('h2').style.color='#4b5661';s.after(n);s=n;cols=n.querySelector('.cols')}c=document.createElement('div');c.className='col';cols.append(c)};
nuevaCol();const pon=(tag,html)=>{const e=document.createElement(tag);e.innerHTML=html;c.append(e);return e};const lleno=()=>c.scrollHeight>c.clientHeight;
for(const z of E){z.p.forEach(([a,b],i)=>{const h=i===0?pon('h4',z.n):null;const e=pon('div','<b>'+a+'</b>'+b);if(lleno()){e.remove();h?.remove();nuevaCol();pon('h4',i?z.n+' (sigue)':z.n);c.append(e)}})}
document.title='Vector, entero';
window.REVISION=[...document.querySelectorAll('section')].flatMap((s,i)=>{const f=s.querySelector('footer')?.getBoundingClientRect().top??s.getBoundingClientRect().bottom;return [...s.querySelectorAll('h1,h2,h3,p,li,dd,span,small')].filter(e=>{const r=e.getBoundingClientRect();return !e.closest('footer')&&(r.bottom>f+1||r.right>1600)}).map(e=>(i+1)+': '+e.textContent.slice(0,50))});
document.documentElement.dataset.revision=JSON.stringify(window.REVISION);document.documentElement.dataset.hojas=document.querySelectorAll('section').length;`;
writeFileSync(join(SAL, "index.html"), `<!doctype html><html lang="es-AR"><meta charset="utf-8"><title>Vector, entero</title><style>${css}</style><body>${hojas}<script>document.fonts.ready.then(()=>{${reparto}})</script></body></html>`);

await Promise.all([...pedidas].map(async ([id, { src, px }]) => {
  const sal = join(SAL, "img", `${id}.jpg`);
  await sharp(src).resize({ width: px, withoutEnlargement: true }).jpeg({ quality: 84, mozjpeg: true, chromaSubsampling: "4:4:4" }).toFile(sal);
}));

const CHROME = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const pdf = join(SAL, "vector-entero.pdf");
const base = ["--headless=new", "--disable-gpu", "--no-first-run", `--user-data-dir=${join(SAL, ".chrome")}`, "--allow-file-access-from-files", "--virtual-time-budget=8000"];
const dom = execFileSync(CHROME, [...base, "--window-size=1600,900", "--dump-dom", `file://${join(SAL, "index.html")}`], { stdio: ["ignore", "pipe", "ignore"], maxBuffer: 1 << 28, timeout: 60000 }).toString();
console.log("hojas", dom.match(/data-hojas="(\d+)"/)?.[1], "· se pasan:", dom.match(/data-revision="([^"]*)"/)?.[1]);
execFileSync(CHROME, [...base, "--no-pdf-header-footer", "--generate-pdf-document-outline", `--print-to-pdf=${pdf}`, `file://${join(SAL, "index.html")}`], { stdio: "ignore", timeout: 90000 });
console.log((statSync(pdf).size / 1e6).toFixed(1), "MB");
