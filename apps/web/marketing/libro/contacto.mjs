// Hoja de contacto para revisar capturas o páginas: node contacto.mjs <salida.jpg> <ancho> <columnas> <archivos…>
import sharp from "sharp";
import { basename } from "node:path";
const [salida, ancho, cols, ...fs] = process.argv.slice(2);
const w = +ancho, c = +cols;
const ims = await Promise.all(fs.map(async (f) => { const b = await sharp(f).resize({ width: w }).toBuffer({ resolveWithObject: true }); return { f, d: b.data, h: b.info.height }; }));
const h = Math.max(...ims.map((i) => i.h)) + 26;
await sharp({ create: { width: c * (w + 10), height: Math.ceil(ims.length / c) * h, channels: 3, background: "#333" } })
  .composite(ims.flatMap((i, k) => { const left = (k % c) * (w + 10), top = Math.floor(k / c) * h; return [{ input: i.d, left, top: top + 24 }, { input: Buffer.from(`<svg width="${w}" height="24"><text x="4" y="17" font-size="15" font-family="Helvetica" fill="#fff">${basename(i.f)}</text></svg>`), left, top }]; }))
  .jpeg({ quality: 80 }).toFile(salida);
