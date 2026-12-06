import { anacIndicator } from "@/lib/madhel-reference";
import { datosAip } from "@/lib/aip";
import { leerMadhel, leerNotams, type FichaAnac } from "@/lib/ficha-anac";
import { deIndicador, notamsDelPais } from "@/lib/notams-descargados";
import { fichaMadhel } from "@/lib/madhel-descargado";

/** La ficha armada con el AIP del disco y lo que se le pase de MADHEL y los NOTAM. */
export function componerFicha(
  icao: string,
  madhel: unknown,
  notams: unknown,
  deDonde: Pick<FichaAnac, "notamsFuente" | "notamsActualizacion" | "notamsCapturadosEn"> = {},
): FichaAnac {
  return {
    icao,
    indicator: anacIndicator(icao),
    madhel: leerMadhel(madhel, icao, datosAip(icao)),
    notams: leerNotams(notams),
    ...deDonde,
  };
}

/**
 * La ficha con lo que tiene el servidor —la copia mensual de MADHEL y la descarga de los NOTAM
 * del país, si está al día— y, para lo que no tenga, lo que trajo el navegador o el teléfono del
 * piloto preguntándole a ANAC (el servidor nunca le pregunta: está bloqueado). Es el `POST` de
 * `/api/notams` y lo usa también `/api/app/aerodromo`.
 */
export function fichaConLoDelPiloto(icao: string, madhelDelPiloto: unknown, notamsDelPiloto: unknown): FichaAnac {
  const madhel = fichaMadhel(anacIndicator(icao)) ?? madhelDelPiloto ?? null;
  const pais = notamsDelPais();
  if (pais) {
    return componerFicha(icao, madhel, deIndicador(pais.items, anacIndicator(icao)), {
      notamsFuente: "descarga",
      notamsActualizacion: pais.actualizacion,
      notamsCapturadosEn: pais.verificado,
    });
  }
  return componerFicha(icao, madhel, notamsDelPiloto ?? null, { notamsFuente: notamsDelPiloto ? "navegador" : null });
}
