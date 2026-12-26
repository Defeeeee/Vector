import { NextRequest, NextResponse } from "next/server";
import { validarPedidoViento } from "@/lib/viento-ruta";
import { vientosDeOpenMeteo } from "@/lib/viento-servidor";

/**
 * POST /api/viento — { puntos: [{ lat, lon, hora }], altitudFt }
 *
 * El viento pronosticado en cada punto (la mitad de cada tramo de la planilla de
 * navegación), a la hora en que se pasa por ahí y a la altitud de crucero. Devuelve, en
 * el mismo orden, `{ direccion, velocidad, horaModelo, niveles }` o `null` donde no se
 * sabe (invariante 2). La cuenta está en `lib/viento-ruta.ts`.
 *
 * Con `altitudesFt: number[]` en lugar de `altitudFt` (la tabla de vientos en altura del
 * plan de vuelo), cada punto trae un arreglo con ese mismo resultado para cada altitud,
 * en el orden pedido. Es el mismo pedido a Open-Meteo: las alturas salen de la misma
 * respuesta.
 *
 * Un solo pedido a Open-Meteo con todas las coordenadas. Se redondea lo que va en la URL
 * (dos decimales, ~1 km, y las horas enteras) para que dos pilotos con la misma ruta
 * compartan el caché de `revalidate`, y se pide sólo la ventana de horas que hace falta.
 *
 * **Open-Meteo gratis es para uso no comercial**: si Vector cobra, hay que pasar a su plan
 * de pago (con clave) o a otra fuente. Cambia sólo `lib/viento-servidor.ts`.
 */
export async function POST(req: NextRequest) {
  // La app de iOS manda su token en `Authorization` (no tiene la cookie).
  const conToken = req.headers.get("authorization")?.startsWith("Bearer ") ?? false;
  if (!conToken && !req.cookies.get("session_token")) return NextResponse.json({ error: "Sin sesión" }, { status: 401 });

  let cuerpo: unknown;
  try {
    cuerpo = await req.json();
  } catch {
    return NextResponse.json({ error: "Pedido ilegible" }, { status: 400 });
  }
  const pedido = validarPedidoViento(cuerpo);
  if ("error" in pedido) return NextResponse.json({ error: pedido.error }, { status: 400 });
  const { puntos, altitudFt, altitudesFt } = pedido;

  const r = await vientosDeOpenMeteo(puntos, altitudesFt ?? [altitudFt!]);
  if ("error" in r) return NextResponse.json({ error: r.error }, { status: 502 });
  return altitudesFt
    ? NextResponse.json({ puntos: r.vientos, altitudesFt, modelo: "Open-Meteo" })
    : NextResponse.json({ puntos: r.vientos.map((v) => v[0]), modelo: "Open-Meteo" });
}
