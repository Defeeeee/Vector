import { describe, expect, it } from "vitest";
import sharp from "sharp";
import { limpiarFotoDeFirma } from "./limpiar-firma-servidor";

/** Una "foto" de papel gris claro con un trazo oscuro en diagonal, en JPEG como la manda la app. */
async function fotoDeFirma(conTrazo: boolean): Promise<Buffer> {
  const w = 900, h = 500;
  const px = Buffer.alloc(w * h * 3);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const i = (y * w + x) * 3;
      // Luz despareja: el papel se oscurece hacia la derecha.
      const papel = 235 - Math.round((x / w) * 25);
      const tinta = conTrazo && x > 100 && x < 800 && Math.abs(y - (100 + (x - 100) * 0.4)) < 5;
      px[i] = tinta ? 25 : papel;
      px[i + 1] = tinta ? 30 : papel;
      px[i + 2] = tinta ? 90 : papel - 5;
    }
  }
  return sharp(px, { raw: { width: w, height: h, channels: 3 } }).jpeg({ quality: 85 }).toBuffer();
}

describe("limpiarFotoDeFirma", () => {
  it("devuelve el trazo recortado, en PNG transparente", async () => {
    const r = await limpiarFotoDeFirma(await fotoDeFirma(true), { modo: "firma" });
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.png.startsWith("data:image/png;base64,")).toBe(true);
    // Recortado a la tinta: más chico que la foto, y más ancho que alto, como el trazo.
    expect(r.ancho).toBeLessThan(900);
    expect(r.ancho).toBeGreaterThan(r.alto);
    const meta = await sharp(Buffer.from(r.png.split(",")[1], "base64")).metadata();
    expect(meta.hasAlpha).toBe(true);
    expect(meta.width).toBe(r.ancho);
  });

  it("gira de a cuartos de vuelta", async () => {
    const r = await limpiarFotoDeFirma(await fotoDeFirma(true), { modo: "firma", giros: 1 });
    expect(r.ok && r.alto > r.ancho).toBe(true);
  });

  it("una hoja sin nada no es una firma", async () => {
    const r = await limpiarFotoDeFirma(await fotoDeFirma(false), { modo: "dorso" });
    expect(r.ok).toBe(false);
  });

  it("algo que no es una imagen se dice", async () => {
    const r = await limpiarFotoDeFirma(Buffer.from("no soy una foto"), { modo: "firma" });
    expect(r).toEqual({ ok: false, error: expect.stringContaining("No se pudo leer la foto") });
  });
});
