import type { Aircraft, Flight, FlightPack, Logbook, PilotDocument, Profile, Transaction } from "@/types";
import type { FajaVuelo, ItemChequeo, Queda } from "@/components/dashboard/InicioEscritorio";
import { cifrasDeCarrera } from "@/lib/horas-carrera";
import { esAlumno, vuelosDesdeLaPpa } from "@/lib/licencias";
import { horasQueFaltanPPA, requisitosPPA } from "@/lib/ppa-progress";
import { horasQueFaltan, requisitosLicencia } from "@/lib/pca-progress";
import { splitRoute } from "@/lib/route";
import { horasDeLaFila, soloVolados } from "@/lib/simulador";
import { costosPorVuelo, gastoDelMes, pesos } from "@/lib/costos";
import { esTravesiaLarga } from "@/lib/travesia-larga";
import { cuantosPendientesDeDdjj } from "@/lib/cad";
import { recencyByClass, recencyWindowDays } from "@/lib/recency";
import { pilotStatus } from "@/lib/pilot-status";
import { documentStatus } from "@/lib/utils";
import { alcanceDelPack, horasQueAlcanzaElSaldo } from "@/lib/pack-adelante";

/**
 * Lo que contesta el inicio, calculado (sacado de `app/dashboard/page.tsx` en la 3.63.0): lo usa
 * la página y `/api/app/inicio`, el de la app de iOS. **Una sola cuenta para los dos**: la app
 * nativa no repite en Swift las reglas de la RAAC (invariante 6).
 */
export interface DatosDelInicio {
  bitacora: Flight[];
  aircraft: Aircraft[];
  profile: Profile | null;
  packs: FlightPack[];
  documents: PilotDocument[];
  logbooks: Logbook[];
  unavailable: string[];
  transactions: Transaction[];
  balance: number;
}

export function armarInicio(datos: DatosDelInicio, hoy: Date) {
  const { bitacora, aircraft, profile, packs, documents, logbooks, unavailable, transactions, balance } = datos;
  /*
    `bitacora` es el libro entero; `flights` es lo que se voló.

    Una sesión de simulador es una fila del libro —el de papel la tiene— pero no es un
    vuelo: no cuenta para la vigencia de 61.060 ni para el gasto del mes. Las dos
    excepciones se pasan a mano y están marcadas donde se usan: el tracker de la PCA,
    que necesita las horas de instrucción del simulador y hace su propio corte, y los
    últimos vuelos, que muestran el libro.
  */
  const flights = soloVolados(bitacora as Flight[], aircraft as Aircraft[]);
  const todayIso = hoy.toISOString().slice(0, 10);

  /** Si esa sección del payload se pudo leer. Ver `unavailable` más arriba. */
  const disponible = (seccion: string) => !unavailable.includes(seccion);
  const documentosDisponibles = disponible("documents");

  // Cuánto salió cada vuelo, del cobro que quedó registrado. Vacío en modo `packs`,
  // donde el vuelo consume horas y no pesos. Ver `src/lib/costos.ts`.
  const costos = costosPorVuelo(transactions as Transaction[]);
  const gastoMes = gastoDelMes(flights as Flight[], costos, todayIso.slice(0, 7));

  /*
    El saldo sólo se muestra si se sabe. Con la consulta de transacciones caída, o sin
    un solo movimiento cargado, el backend manda cero — y "$ 0" se leería como "no
    tenés plata" cuando lo cierto es "no lo sabemos".
  */
  const saldoConocido =
    profile?.tracking_mode === "balance" && disponible("transactions") && transactions.length > 0;

  const licencia = profile?.license_type?.toUpperCase() ?? "";
  const vaALaComercial = (licencia.includes("PPA") || licencia.includes("PRIVADO")) && !licencia.includes("PCA");
  // El alumno va a la PPA. Y quien ya la rindió cuenta desde esa fecha: las horas de
  // alumno no suman para la PCA (ver `lib/licencias.ts`). Sin fecha, cuentan todas.
  const alumno = esAlumno(profile?.license_type);
  const desdeLaPpa = vuelosDesdeLaPpa(bitacora as Flight[], profile?.fecha_ppa);

  const packsActivos = (packs as FlightPack[]).filter((p) => p.is_active);
  const requisitos = alumno
    ? requisitosPPA(bitacora as Flight[], { aircraft: aircraft as Aircraft[], logbooks: logbooks as Logbook[], travesiaLarga: esTravesiaLarga })
    : vaALaComercial
      ? requisitosLicencia(desdeLaPpa, logbooks as Logbook[], aircraft as Aircraft[])
      : null;
  const faltaHoras = requisitos ? (alumno ? horasQueFaltanPPA(requisitos) : horasQueFaltan(requisitos)) : null;
  const MESES = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
  const carrera = cifrasDeCarrera(vuelosDesdeLaPpa(flights as Flight[], alumno ? null : profile?.fecha_ppa), logbooks as Logbook[], todayIso, { alumno });

  /* ----------------------------------------------- el inicio del escritorio (3.11.0) --- */
  const estado = pilotStatus(
    documents as PilotDocument[],
    recencyByClass(flights as Flight[], aircraft as Aircraft[], recencyWindowDays(profile?.license_type)),
    flights as Flight[],
    hoy,
    documentosDisponibles,
    { alumno }
  );
  const MESES_MAY = MESES.map((m) => m.toUpperCase());
  const fajas: FajaVuelo[] = [...(bitacora as Flight[])]
    .sort((a, b) => (b.date + (b.takeoff ?? "")).localeCompare(a.date + (a.takeoff ?? "")))
    .slice(0, 5)
    .map((f) => {
      const avion = (aircraft as Aircraft[]).find((a) => a.id === f.aircraft_id);
      const sim = Boolean(avion?.is_simulator);
      const [o, d] = splitRoute(f.route, "");
      return {
        id: f.id,
        tipo: sim ? "SIM" : d && d !== o ? "TRV" : "LOC",
        fecha: `${f.date.slice(8, 10)} ${MESES_MAY[Number(f.date.slice(5, 7)) - 1] ?? ""}`,
        ruta: d ? `${o} → ${d}` : o,
        matricula: avion?.registration ?? "",
        modelo: avion?.icao || avion?.type || "",
        horas: horasDeLaFila(f, sim).toFixed(1).replace(".", ","),
      };
    });
  // La lista de chequeo: lo que vence, de lo más cercano a lo más lejano, y lo que pide el CAD.
  const chequeo: ItemChequeo[] = [];
  if (disponible("flights")) {
    chequeo.push({
      etiqueta: "Experiencia reciente",
      valor: estado.estado === "sin_recencia" ? "Vencida" : estado.estado === "inactividad_prolongada" ? "Inactivo" : "Al día",
      tono: estado.estado === "sin_recencia" || estado.estado === "inactividad_prolongada" ? "mal" : "ok",
    });
  }
  if (documentosDisponibles) {
    (documents as PilotDocument[])
      .map((d) => ({ d, st: documentStatus(d.expiry_date) }))
      .filter((x) => x.st.daysRemaining !== null)
      .sort((a, b) => (a.st.daysRemaining ?? 0) - (b.st.daysRemaining ?? 0))
      .slice(0, 4)
      .forEach(({ d, st }) => {
        const dias = st.daysRemaining ?? 0;
        chequeo.push({
          etiqueta: d.name,
          valor: dias < 0 ? "Vencido" : dias === 0 ? "Hoy" : dias > 90 ? `${Math.round(dias / 30)} m` : `${dias} d`,
          tono: st.tone === "expired" || st.tone === "critical" ? "mal" : st.tone === "warning" ? "aviso" : "ok",
          vence: d.expiry_date ?? null,
        });
      });
  }
  const pendientesDdjj = cuantosPendientesDeDdjj(bitacora as Flight[]);
  // Sólo para quien usa el CAD desde Vector: a los demás, un "0" sería ruido.
  if (profile?.cad_leido_at) {
    chequeo.push({ etiqueta: "CAD · DDJJ pendientes", valor: String(pendientesDdjj), tono: pendientesDdjj > 0 ? "aviso" : "neutro" });
  }
  const DIA_MES = (iso: string) => `${Number(iso.slice(8, 10))} ${MESES[Number(iso.slice(5, 7)) - 1] ?? ""}`;
  const quedaEscritorio: Queda | null =
    profile?.tracking_mode === "balance"
      ? saldoConocido
        ? (() => {
            const porHora = gastoMes.horas > 0 ? gastoMes.pesos / gastoMes.horas : null;
            const alcanza = horasQueAlcanzaElSaldo(balance, porHora);
            return {
              modo: "saldo" as const,
              saldo: balance,
              saldoTexto: `${balance < 0 ? "−" : ""}${pesos(Math.abs(balance))}`,
              mes: gastoMes.pesos > 0 ? `${pesos(gastoMes.pesos)} · ${gastoMes.vuelos} ${gastoMes.vuelos === 1 ? "vuelo" : "vuelos"} · ${gastoMes.horas.toFixed(1).replace(".", ",")} h` : null,
              porHora: porHora !== null ? pesos(porHora) : null,
              alcanzaHoras: alcanza !== null ? alcanza.toFixed(1).replace(".", ",") : null,
            };
          })()
        : null
      : packsActivos.length
        ? (() => {
            const restan = packsActivos.reduce((t, p) => t + p.remaining_hours, 0);
            const total = packsActivos.reduce((t, p) => t + p.total_hours, 0);
            const alcance = alcanceDelPack(restan, carrera.ultimos30, todayIso);
            return {
              modo: "pack" as const,
              restan,
              total,
              detalle: packsActivos.length === 1 ? packsActivos[0].name : `${packsActivos.length} packs`,
              alcanza: alcance.fecha ? DIA_MES(alcance.fecha) : null,
              ritmo: alcance.ritmoMensual,
              poco: alcance.poco,
            };
          })()
        : null;
  const licenciaEscritorio =
    requisitos && disponible("flights")
      ? {
          meta: (alumno ? "PPA" : "PCA") as "PPA" | "PCA",
          seccion: alumno ? "61.520(a)" : "61.620",
          requisitos: requisitos.filter((r) => r.grupo === "pca"),
          faltan: faltaHoras ?? 0,
        }
      : null;
  return {
    nombre: profile?.first_name || "Comandante",
    alumno,
    estado: disponible("flights") || documentosDisponibles ? estado : null,
    carrera: disponible("flights") ? carrera : null,
    licencia: licenciaEscritorio,
    queda: quedaEscritorio,
    fajas: disponible("flights") ? fajas : [],
    chequeo,
    pendientesDdjj,
    disponible: { flights: disponible("flights"), aircraft: disponible("aircraft"), profile: disponible("profile"), documents: documentosDisponibles },
    flights,
  };
}
