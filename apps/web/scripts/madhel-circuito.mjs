/**
 * Las oraciones de la ficha de MADHEL que dicen **cómo es el circuito de tránsito** de un aeródromo:
 * de qué lado, a qué altura y cuán lejos. Van tal cual a `madhel-fichas.tsv`, separadas por " | ", y las
 * lee `src/lib/circuito.ts`. Acá no se interpreta nada.
 *
 * Salen sólo de las normas particulares y la ATZ. Quedan afuera las que nombran el circuito para otra cosa
 * (una frecuencia, un obstáculo, el de otro aeródromo) y **cualquiera con pinta de llevar un teléfono**: el
 * archivo va a un repo público.
 */
export function textosDeCircuito(ficha) {
  const d = ficha?.data ?? {};
  const fuentes = [d.norms?.particular?.content, d.norms?.general?.content, d.atz].filter((t) => typeof t === "string");
  const out = [];
  for (const f of fuentes) {
    const texto = f.replace(/<[^>]+>/g, " ").replace(/\*\*/g, "").replace(/\s+/g, " ");
    // Un punto entre cifras ("0.5 NM") no corta; "Nº.", "AD." seguidos de minúscula tampoco.
    for (const cruda of texto.split(/(?<=[^\d]|\d(?=\.\s))\.\s+(?=[A-ZÁÉÍÓÚÑ\d(•-])|;\s+|•|\s+(?=[a-h]\)\s)/)) {
      const o = cruda.trim().replace(/^[-–\s]+/, "").replace(/\.$/, "");
      if (!/\bcircuitos? (?:de |en )?(?:tr[aá]nsito|para)|\bsentido de circuito|virajes se efectuar[aá]n/i.test(o)) continue;
      if (/MHz|\bfrecuencia|^(?:CTN|OBST|PREC|precauci[oó]n)\b|\bluces\b|autorizaci[oó]n de (?:C[OÓ]RDOBA|TWR)|por encima del circuito|tienen prioridad|fuera del circuito/i.test(o)) continue;
      if (/\(0?\d{2,5}\)|\d{4}-\d{4}|\d{8,}(?![.,]?\d*[SW])/.test(o)) continue;
      if (o.length < 500 && !out.includes(o)) out.push(o);
    }
  }
  return out;
}
