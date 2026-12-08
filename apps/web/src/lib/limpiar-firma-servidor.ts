import sharp from "sharp";
import {
  ANCHO_MAX_DORSO,
  ANCHO_MAX_FIRMA,
  TOPE_CHARS_DORSO,
  TOPE_CHARS_FIRMA,
  limpiarFirma,
  reducir,
  rotar90,
  type ImagenRgba,
  type TintaFirma,
} from "@/lib/limpiar-firma";

/**
 * La limpieza de `CapturaFirma`, en el servidor, para la app de iOS (Fase 5 del plan 12): la app no
 * repite `limpiarFirma` en Swift, manda la foto y recibe el PNG limpio. **Es el mismo código**
 * (`lib/limpiar-firma.ts`, puro); lo único que cambia es quién decodifica la foto y codifica el
 * PNG: acá `sharp` en vez del `canvas` del navegador.
 *
 * La diferencia con la web, y la app lo dice: la foto pasa por el servidor de Vector (no por un
 * servicio de afuera) y **no se guarda**; recién se guarda el PNG cuando el piloto toca Guardar.
 */

export interface OpcionesDeLaApp {
  modo: "firma" | "dorso";
  /** -1 (menos trazo) a 1 (más trazo). */
  ajuste?: number;
  /** `undefined`: lo de `CapturaFirma` (en el dorso, conservando colores). */
  colores?: boolean;
  tinta?: TintaFirma;
  /** Cuartos de vuelta, como el botón "Girar". */
  giros?: number;
}

/** El lado con el que trabaja `CapturaFirma` (achica la foto a 1400 antes de limpiar). */
const LADO_DE_TRABAJO = 1400;

export async function limpiarFotoDeFirma(
  foto: Buffer,
  op: OpcionesDeLaApp
): Promise<{ ok: true; png: string; ancho: number; alto: number } | { ok: false; error: string }> {
  const dorso = op.modo === "dorso";
  let crudo: ImagenRgba;
  try {
    // `rotate()` sin ángulo endereza según el EXIF, como `createImageBitmap` en el navegador.
    const { data, info } = await sharp(foto, { failOn: "none" })
      .rotate()
      .resize({ width: LADO_DE_TRABAJO, height: LADO_DE_TRABAJO, fit: "inside", withoutEnlargement: true })
      .ensureAlpha()
      .raw()
      .toBuffer({ resolveWithObject: true });
    crudo = { width: info.width, height: info.height, data: new Uint8ClampedArray(data.buffer, data.byteOffset, data.length) };
  } catch {
    return { ok: false, error: "No se pudo leer la foto. Probá con otra (JPEG o PNG)." };
  }

  const tope = dorso ? TOPE_CHARS_DORSO : TOPE_CHARS_FIRMA;
  let ancho = dorso ? ANCHO_MAX_DORSO : ANCHO_MAX_FIRMA;
  const giros = Number.isInteger(op.giros) ? op.giros! : 0;
  let img = limpiarFirma(rotar90(crudo, giros), {
    ajuste: Math.max(-1, Math.min(1, Number(op.ajuste) || 0)),
    conservarColores: op.colores ?? dorso,
    tinta: op.tinta === "negro" ? "negro" : "azul",
    anchoMax: ancho,
  });
  if (!img) return { ok: false, error: "No encontramos una firma en la foto. Probá sobre papel liso, con buena luz y más cerca." };

  // Si el PNG no entra en el tope del backend, se achica de a poco (igual que `CapturaFirma`).
  let url = "";
  for (let i = 0; i < 8; i++) {
    const png = await sharp(Buffer.from(img.data.buffer, img.data.byteOffset, img.data.length), { raw: { width: img.width, height: img.height, channels: 4 } })
      .png({ compressionLevel: 9 })
      .toBuffer();
    url = `data:image/png;base64,${png.toString("base64")}`;
    if (url.length <= tope) break;
    ancho = Math.round(ancho * 0.8);
    img = reducir(img, ancho);
  }
  if (url.length > tope) return { ok: false, error: "La firma quedó demasiado pesada. Probá con una foto más cerca y sin fondo." };
  return { ok: true, png: url, ancho: img.width, alto: img.height };
}
