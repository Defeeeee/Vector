import { SITIO_URL } from "@/lib/sitio";
import { camposHourlyViento, leerRespuestaOpenMeteo, vientoEnPunto, type PuntoViento } from "@/lib/viento-ruta";

/**
 * El pedido a Open-Meteo, para `/api/viento` y para la pantalla de planificar de la app
 * (`/api/app/preparar`). Uno solo con todas las coordenadas; lo que va en la URL se redondea para
 * que dos pilotos con la misma ruta compartan el caché. **Gratis es para uso no comercial**: si
 * Vector cobra, se cambia acá.
 */
const HORA_MS = 3600_000;
const USER_AGENT = `Vector (${SITIO_URL})`;
const iso = (ms: number) => new Date(ms).toISOString().slice(0, 16);

export interface VientoPronosticado {
  direccion: number;
  velocidad: number;
  horaModelo: number;
  niveles: number[];
}

/** `vientos[p][a]`: el viento del punto `p` a la altitud `a`, o `null` donde no se sabe. */
export async function vientosDeOpenMeteo(
  puntos: PuntoViento[],
  altitudesFt: number[],
): Promise<{ vientos: (VientoPronosticado | null)[][] } | { error: string }> {
  const horas = puntos.map((p) => p.horaMs);
  // Con 3 h de margen a cada lado: es lo que `horaMasCercana` tolera.
  const desde = Math.floor((Math.min(...horas) - 3 * HORA_MS) / HORA_MS) * HORA_MS;
  const hasta = Math.ceil((Math.max(...horas) + 3 * HORA_MS) / HORA_MS) * HORA_MS;
  const url =
    `https://api.open-meteo.com/v1/forecast` +
    `?latitude=${puntos.map((p) => p.lat.toFixed(2)).join(",")}` +
    `&longitude=${puntos.map((p) => p.lon.toFixed(2)).join(",")}` +
    `&hourly=${camposHourlyViento()}&wind_speed_unit=kn&timezone=UTC` +
    `&start_hour=${iso(desde)}&end_hour=${iso(hasta)}`;
  try {
    const res = await fetch(url, {
      headers: { "User-Agent": USER_AGENT },
      // El modelo se actualiza cada pocas horas: media hora alcanza.
      next: { revalidate: 1800 },
      signal: AbortSignal.timeout(10000),
    });
    if (!res.ok) return { error: "El servicio de pronóstico no respondió" };
    const lugares = leerRespuestaOpenMeteo(await res.json(), puntos.length);
    return {
      vientos: puntos.map((p, k) =>
        altitudesFt.map((a) => {
          const r = vientoEnPunto(lugares[k], p.horaMs, a);
          return r ? { direccion: r.viento.direccion, velocidad: r.viento.velocidad, horaModelo: r.horaModeloMs, niveles: r.nivelesHPa } : null;
        }),
      ),
    };
  } catch {
    return { error: "No se pudo contactar el servicio de pronóstico" };
  }
}
