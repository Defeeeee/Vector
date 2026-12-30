import { PDFDocument } from "pdf-lib";
import { esAlumno, vuelosDesdeLaPpa } from "@/lib/licencias";
import { apellidoYNombre, armarLibro, fechaDeGeneracion, renglonesDeLaHoja, valoresDeApertura, vuelosDeUnLibro, type RenglonLibro } from "@/lib/libro-anac";
import { pdfDelLibro, type CertificacionParaPdf, type DorsoParaPdf } from "@/lib/libro-anac-pdf";
import { aclaracionDePersona, bloquesDelDorso, dorsosPorHoja, firmaDelRenglon, firmasDeLosRenglones, sumaFirmasDeLosVuelos, type ConstanciaVuelo, type DorsoHoja, type FirmaCertificante } from "@/lib/firmas-libro";
import { conHorasDeAlumno } from "@/lib/libro-alumno";
import type { Aircraft, Flight, Logbook, Profile } from "@/types";

/**
 * El libro de vuelo en PDF, armado con los datos del backend. Lo usan la descarga de la web
 * (`/api/bitacora/libro-anac`, con la sesión) y el copiloto de WhatsApp (con la clave del
 * piloto): el mismo libro, de las mismas fuentes, por los dos caminos.
 *
 * `leer` pide una ruta del backend ya autenticada. Ver la ruta de la web para las reglas:
 * un libro por PDF, el principal si no se elige, y nada inventado.
 */
/** Los bytes de un `data:image/png;base64,…`, o `undefined` si no es un PNG. */
export function pngDeDataUrl(dataUrl: string | null | undefined): Uint8Array | undefined {
  const m = /^data:image\/png;base64,([A-Za-z0-9+/=]+)$/.exec(dataUrl ?? "");
  if (!m) return undefined;
  const bytes = Uint8Array.from(Buffer.from(m[1], "base64"));
  // La firma PNG empieza con su firma de archivo: 89 50 4E 47.
  return bytes.length > 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 ? bytes : undefined;
}

export type ResultadoLibro =
  | { ok: true; bytes: Uint8Array; archivo: string; libro: string | null; vuelos: number; hojas?: number }
  | { ok: false; status: 401 | 404 | 502; error: string };

export async function armarPdfDelLibro(
  leer: (ruta: string) => Promise<Response>,
  opciones: { libroId?: string | null; libroNombre?: string | null;
    ahora?: Date;
    conFirma?: boolean;
    /** Las firmas de los certificantes en la celda de cada vuelo (`?certificaciones=1`). */
    conCertificaciones?: boolean;
    /** El dorso de cada hoja, página por página (`?dorsos=1`). */
    conDorsos?: boolean;
    /**
     * Sólo esa hoja (1 = la primera), con su dorso si `conDorsos`: la vista previa de «Firmas
     * del libro». Se arma el libro entero (los totales de la hoja anterior dependen de todas) y
     * se recortan sus páginas.
     */
    hoja?: number;
    /**
     * Para mirar, no para presentar: lo que falte (tu firma, ninguna firma de certificante)
     * queda en blanco en vez de cortar con un error.
     */
    vistaPrevia?: boolean;
  } = {}
): Promise<ResultadoLibro> {
  const [perfilesRes, vuelosRes, avionesRes, librosRes] = await Promise.all([leer("/profiles"), leer("/flights"), leer("/aircraft"), leer("/logbooks")]);
  if ([perfilesRes, vuelosRes, avionesRes, librosRes].some((r) => r.status === 401)) {
    return { ok: false, status: 401, error: "Tu sesión venció. Volvé a entrar." };
  }
  if (![perfilesRes, vuelosRes, avionesRes, librosRes].every((r) => r.ok)) {
    // Un libro al que le falta una parte no se entrega: sería un documento que se
    // presenta ante ANAC con horas de menos.
    return { ok: false, status: 502, error: "No se pudo armar el libro: faltó una parte de tus datos. Probá de nuevo en un momento." };
  }

  const perfil = ((await perfilesRes.json()) as Profile[])[0] ?? null;
  // El alumno piloto no tiene libro de vuelo (Federico, 2026-09-24): ver `lib/licencias.ts`.
  if (esAlumno(perfil?.license_type)) return { ok: false, status: 404, error: "Como alumno piloto no llevás libro de vuelo." };
  // Las horas de alumno no van al libro: arranca el día que rindió la PPA. Sin fecha
  // —quien nunca fue alumno en Vector—, van todos los vuelos, como siempre.
  const vuelos = vuelosDesdeLaPpa((await vuelosRes.json()) as Flight[], perfil?.fecha_ppa);
  const aeronaves = (await avionesRes.json()) as Aircraft[];
  const libros = (await librosRes.json()) as Logbook[];

  const principal = libros.find((l) => l.is_default) ?? libros[0] ?? null;
  const porNombre = opciones.libroNombre?.trim().toLowerCase();
  const libro =
    libros.find((l) => l.id === opciones.libroId) ??
    (porNombre ? libros.find((l) => l.name?.trim().toLowerCase() === porNombre) : undefined) ??
    principal;
  const delLibro = vuelosDeUnLibro(vuelos, libros, libro);

  const apertura = valoresDeApertura(libro);
  // Cada libro corta la hoja donde la corta el de papel (Hangar → Libros de vuelo).
  const renglonesPorHoja = renglonesDeLaHoja(libro);
  const hojas = armarLibro({ vuelos: delLibro, aeronaves, apertura, renglonesPorHoja });
  // Las de alumno van adelante con su propia numeración: `hojas` sigue siendo la que numera los
  // dorsos y la vista previa.
  const todas = conHorasDeAlumno(hojas, libro?.horas_alumno, aeronaves, renglonesPorHoja);
  if (!todas) {
    return { ok: false, status: 502, error: "Este libro tiene horas de aeroaplicador y de alumno piloto, que van en la misma columna. No se puede armar así." };
  }
  const ahora = opciones.ahora ?? new Date();

  // "PDF firmado": la firma que el piloto guardó al firmar un plan de vuelo.
  let firmaPng: Uint8Array | undefined;
  if (opciones.conFirma) {
    const r = await leer("/planes-de-vuelo/firma");
    const png = r.ok ? ((await r.json().catch(() => null)) as { png?: string } | null)?.png : undefined;
    firmaPng = pngDeDataUrl(png);
    if (!firmaPng && !opciones.vistaPrevia) {
      return { ok: false, status: 404, error: "Todavía no guardaste tu firma. Se guarda la primera vez que firmás un plan de vuelo." };
    }
  }

  // Las firmas de los certificantes: sólo si el piloto las pidió. Si las pidió y no hay
  // ninguna guardada, se le dice (un PDF "con firmas" sin firmas sería un engaño).
  let certificaciones: ((r: RenglonLibro) => CertificacionParaPdf | null) | undefined;
  let constancias: Map<string, Uint8Array[]> | undefined;
  if (opciones.conCertificaciones) {
    const r = await leer("/firmas/certificantes");
    if (!r.ok) {
      return { ok: false, status: 502, error: "No se pudieron leer las firmas de los certificantes. Probá de nuevo en un momento." };
    }
    const firmas = ((await r.json().catch(() => [])) as FirmaCertificante[]).filter((f) => pngDeDataUrl(f.png));
    // Las constancias del frente (la foto del sello real de una autoridad, migración 051) van
    // con "Con las firmas de los certificantes": también son marcas de otro.
    const rc = await leer("/firmas/constancias");
    if (!rc.ok) {
      return { ok: false, status: 502, error: "No se pudieron leer las constancias de tus vuelos. Probá de nuevo en un momento." };
    }
    constancias = new Map();
    for (const c of (await rc.json().catch(() => [])) as ConstanciaVuelo[]) {
      const png = pngDeDataUrl(c.png);
      if (png) constancias.set(c.flight_id, [...(constancias.get(c.flight_id) ?? []), png]);
    }
    // Un PDF "con firmas" sin ninguna firma ni constancia sería un engaño: se le dice.
    if (!firmas.length && !constancias.size && !opciones.vistaPrevia) {
      return { ok: false, status: 404, error: "Todavía no guardaste ninguna firma de certificante ni constancia. Se cargan en Bitácora → Vuelos → Firmas del libro." };
    }
    certificaciones = (renglon) => {
      const f = firmaDelRenglon(renglon.certificante, firmas);
      const png = f ? pngDeDataUrl(f.png) : undefined;
      return f && png ? { id: f.id, png, nombre: f.nombre, licencia: f.licencia } : null;
    };
  }

  // El dorso de cada hoja de este libro: sus fotos, los sellos elegidos (migración 049) y, solas,
  // las firmas de quienes certificaron sus vuelos (migración 052): el sello de cada persona o, si
  // no tiene, su firma con su nombre abajo.
  let dorsos: Map<number, DorsoParaPdf> | undefined;
  if (opciones.conDorsos) {
    const rf = await leer("/firmas/certificantes");
    if (!rf.ok) {
      return { ok: false, status: 502, error: "No se pudieron leer las firmas con sello para los dorsos. Probá de nuevo en un momento." };
    }
    const personas = (await rf.json().catch(() => [])) as FirmaCertificante[];
    // Las imágenes por id (una sola vez cada una: la misma persona firma muchas hojas).
    const sellos = new Map<string, Uint8Array>();
    const personaDeSello = new Map<string, string>();
    const deLaPersona = new Map<string, { png: Uint8Array; pie: string }>();
    for (const f of personas) {
      const png = pngDeDataUrl(f.png);
      if (png) deLaPersona.set(f.id, { png, pie: aclaracionDePersona(f) });
      for (const sello of f.sellos ?? []) {
        const s = pngDeDataUrl(sello.png);
        if (s) sellos.set(sello.id, s);
        personaDeSello.set(sello.id, f.id);
      }
    }
    // Sólo cuenta una persona cuya firma se pueda dibujar: si no, ni el sello ni la firma.
    const conImagen = personas.filter((f) => deLaPersona.has(f.id) || (f.sellos ?? []).some((x) => sellos.has(x.id)));
    const r = await leer(`/firmas/dorsos${libro ? `?logbook_id=${encodeURIComponent(libro.id)}` : ""}`);
    if (!r.ok) {
      return { ok: false, status: 502, error: "No se pudieron leer los dorsos de las hojas. Probá de nuevo en un momento." };
    }
    const porHoja = dorsosPorHoja((await r.json().catch(() => [])) as DorsoHoja[], libro?.id);
    dorsos = new Map();
    hojas.forEach((h, i) => {
      const numero = i + 1;
      const d = porHoja.get(numero);
      const automaticas = sumaFirmasDeLosVuelos(d) ? firmasDeLosRenglones(h.renglones, conImagen) : [];
      if (!d && !automaticas.length) return;
      // Cada firma (foto, sello o persona) con el texto que avala arriba, y los textos sueltos al final (migración 050).
      const fotos = new Map((d?.fotos ?? []).map((f) => [`foto:${f.id}`, pngDeDataUrl(f.png)]));
      const bloques = bloquesDelDorso(d ?? {}, new Set(sellos.keys()), 12, automaticas, personaDeSello).flatMap((b) => {
        if (b.firma?.startsWith("persona:")) {
          const p = deLaPersona.get(b.firma.slice(8));
          return p ? [{ png: p.png, texto: b.texto, pie: p.pie }] : b.texto ? [{ png: null, texto: b.texto }] : [];
        }
        const png = b.firma ? (b.firma.startsWith("foto:") ? fotos.get(b.firma) : sellos.get(b.firma.slice(6))) ?? null : null;
        return [{ png, texto: b.texto }];
      });
      dorsos!.set(numero, { bloques, aclaracion: d?.aclaracion, fecha: d?.fecha });
    });
  }

  const bytes = await pdfDelLibro(
    todas,
    {
      apellidoYNombre: apellidoYNombre(perfil?.first_name, perfil?.last_name),
      licencia: perfil?.license_type && perfil.license_type !== "-" ? perfil.license_type : "",
      licenciaNumero: perfil?.licencia_numero ?? "",
      legajo: perfil?.legajo ?? "",
      libro: libros.length > 1 ? libro?.name : undefined,
    },
    { generado: fechaDeGeneracion(ahora), apertura, renglonesPorHoja, firmaPng, certificaciones, dorsos, constancias, horasDeAlumno: libro?.horas_alumno }
  );

  // Una sola hoja: sus páginas (la hoja y, con dorsos, el dorso que va justo después).
  if (opciones.hoja !== undefined) {
    if (!Number.isInteger(opciones.hoja) || opciones.hoja < 1 || opciones.hoja > hojas.length) {
      return { ok: false, status: 404, error: `Ese libro tiene ${hojas.length === 1 ? "una hoja" : `${hojas.length} hojas`}.` };
    }
    const porHoja = dorsos ? 2 : 1;
    const entero = await PDFDocument.load(bytes);
    const una = await PDFDocument.create();
    const desde = (todas.length - hojas.length + opciones.hoja - 1) * porHoja;
    const paginas = await una.copyPages(entero, Array.from({ length: porHoja }, (_, k) => desde + k).filter((i) => i < entero.getPageCount()));
    paginas.forEach((p) => una.addPage(p));
    return { ok: true, bytes: await una.save(), archivo: `hoja-${opciones.hoja}.pdf`, libro: libros.length > 1 ? (libro?.name ?? null) : null, vuelos: hojas[opciones.hoja - 1].renglones.length, hojas: hojas.length };
  }

  const apellido = (perfil?.last_name ?? "piloto")
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
  return {
    ok: true,
    bytes,
    archivo: `libro-de-vuelo-${apellido || "piloto"}-${ahora.toISOString().slice(0, 10)}${firmaPng ? "-firmado" : ""}${certificaciones ? "-certificado" : ""}${dorsos ? "-con-dorsos" : ""}.pdf`,
    libro: libros.length > 1 ? (libro?.name ?? null) : null,
    vuelos: delLibro.length,
  };
}
