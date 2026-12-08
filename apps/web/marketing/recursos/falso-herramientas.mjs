// Backend falso de las Herramientas de la app de iOS (checklists y peso y balanceo).
// `backend-falso.mjs` ya contesta `/api/checklists` (CRUD y `/aviones`) y el PATCH de
// `/api/aircraft/{id}`: acá sólo se siembran los datos de ejemplo y se devuelve `undefined` para
// que todo lo demás siga su camino. Todo es **inventado**: no es de ninguna escuela ni avión real.
let sembrado = false;

const TEXTO_EJEMPLO = `> Ejemplo genérico e inventado: cargá la de tu escuela o tu avión.
# Antes de arrancar
- Documentos del avión: A BORDO
- Llave de contacto: RETIRADA
- Combustible: VERIFICAR CANTIDAD
  - Tanque izquierdo
  - Tanque derecho
- Purga de combustible: HECHA
> Si hay agua o sedimentos, no volar.
# Arranque
- Frenos: PUESTOS
- Mezcla: RICA
- Luz anticolisión: ENCENDIDA
# Antes del despegue
- Instrumentos: REVISADOS
- Compensador: DESPEGUE
- Pedido de rodaje y pista: HECHO`;

export function rutas(req, ruta, json, ctx) {
  if (!sembrado) {
    sembrado = true;
    const a1 = ctx.aviones?.find((x) => x.id === "a1");
    if (ctx.checklistsFalsas && ctx.checklistsFalsas.length === 0) {
      const c = { id: "00000000-0000-4000-8000-0000000000c1", nombre: "Checklist de ejemplo", texto: TEXTO_EJEMPLO, updated_at: "2026-11-20T12:00:00Z" };
      ctx.checklistsFalsas.push(c);
      if (a1) a1.checklist_id = c.id;
    }
    if (a1 && !a1.peso_balanceo) {
      // DATOS INVENTADOS para probar la pantalla; no son de ningún manual.
      a1.peso_balanceo = {
        unidadPeso: "kg", unidadBrazo: "m",
        vacio: { peso: 500, brazo: 1.0 },
        estaciones: [
          { id: "delanteros", nombre: "Piloto y acompañante (inventado)", brazo: 0.9, max: 200 },
          { id: "equipaje", nombre: "Equipaje (inventado)", brazo: 1.9, max: 40 },
          { id: "combustible", nombre: "Combustible (inventado)", brazo: 1.1, max: 92, combustible: true },
        ],
        maxDespegue: 760, maxAterrizaje: 760,
        envolvente: [[0.89, 500], [0.89, 760], [1.04, 760], [1.17, 600], [1.17, 500]],
      };
    }
  }
  return undefined;
}
