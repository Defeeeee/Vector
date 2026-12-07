import type { Aircraft, Flight, Logbook } from "@/types";
import {
  PERIODS,
  allAirports,
  allRoutes,
  anacMatrix,
  buildInsights,
  byAircraft,
  distanceTotals,
  filterByPeriod,
  headlineStats,
  matrizConApertura,
  openingTotals,
  statsConApertura,
  timeOfDay,
  topAirports,
  topRoutes,
  type Period,
} from "@/lib/summary";
import { compararConElPromedio, racha } from "@/lib/actividad";
import { horasAcumuladas, horasPorMes } from "@/lib/tendencia";
import { buildActivityHeatmap } from "@/lib/utils";
import { soloVolados } from "@/lib/simulador";

/**
 * El Resumen ya calculado para la app de iOS (`/api/app/resumen`): los mismos números que la
 * pantalla del Resumen (`SummaryClient`, `ComoVenisVolando`, los gráficos y el heatmap), para los
 * cinco períodos de una vez, así la app cambia de período sin volver a pedir. La app no repite
 * ninguna cuenta (plan 12, "la regla de los cálculos").
 */

export interface AerodromoResumen {
  name: string;
  label: string;
  lat?: number;
  lon?: number;
  city?: string;
}

export function armarResumenApp(e: {
  bitacora: Flight[];
  aircraft: Aircraft[];
  logbooks: Logbook[];
  todayIso: string;
  ubicar: (icao: string) => AerodromoResumen | null;
}) {
  // Lo que mide vuelo no cuenta simuladores (invariante 4), igual que la página.
  const flights = soloVolados(e.bitacora, e.aircraft);
  const detalles: Record<string, AerodromoResumen> = {};
  for (const a of allAirports(flights)) {
    const hit = e.ubicar(a.icao);
    if (hit) detalles[a.icao] = hit;
  }
  const nombre = (icao: string) => detalles[icao]?.label || detalles[icao]?.name || null;

  const periodos = PERIODS.map(({ key, label }) => {
    const scoped = filterByPeriod(flights, key as Period, e.todayIso);
    // Las horas de apertura sólo suman a "todo": no tienen fecha (invariante 5).
    const opening = key === "todo" ? openingTotals(e.logbooks) : null;
    return {
      clave: key,
      etiqueta: label,
      stats: statsConApertura(headlineStats(scoped), opening),
      aperturaHoras: opening?.totalHours ?? 0,
      matriz: matrizConApertura(anacMatrix(scoped), opening),
      millas: distanceTotals(scoped, detalles),
      aerodromos: topAirports(scoped).map((a) => ({ ...a, nombre: nombre(a.icao), lat: detalles[a.icao]?.lat ?? null, lon: detalles[a.icao]?.lon ?? null })),
      totalAerodromos: allAirports(scoped).length,
      rutas: topRoutes(scoped),
      totalRutas: allRoutes(scoped).length,
      horario: timeOfDay(scoped),
      aviones: byAircraft(scoped, e.aircraft),
      ideas: buildInsights(scoped, e.aircraft),
    };
  });

  return {
    hoy: e.todayIso,
    racha: racha(flights, e.todayIso),
    esteMes: compararConElPromedio(flights, e.todayIso),
    porMes: horasPorMes(flights, e.todayIso, 12),
    acumuladas: horasAcumuladas(flights, e.todayIso, openingTotals(e.logbooks).totalHours),
    heatmap: buildActivityHeatmap(flights),
    periodos,
  };
}
