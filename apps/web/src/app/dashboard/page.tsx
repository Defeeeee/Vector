import { redirect } from "next/navigation";
import { Suspense } from "react";
import { apiFetch } from "@/lib/api";
import { Flight, Aircraft, FlightPack, PilotDocument, Logbook, Transaction, Profile } from "@/types";
import ChangelogNotice from "@/components/dashboard/ChangelogNotice";
import PlanesParaRegistrar from "@/components/dashboard/plan-de-vuelo/PlanesParaRegistrar";
import PrimerosPasos from "@/components/dashboard/PrimerosPasos";
import InstalarVector from "@/components/dashboard/InstalarVector";
import TuRedInicio from "@/components/social/TuRedInicio";
import { estadoOnboarding } from "@/lib/onboarding";
import PendientesDdjj from "@/components/dashboard/cad/PendientesDdjj";
import AvionesIncompletos from "@/components/dashboard/AvionesIncompletos";
import { leidoDelCad } from "@/lib/cad";
import InicioEscritorio from "@/components/dashboard/InicioEscritorio";
import { armarInicio } from "@/lib/inicio";
import { SECCIONES, hrefDeSeccion } from "@/lib/secciones";

/**
 * Los endpoints que necesita esta pantalla, en paralelo.
 *
 * Estaban encadenados sin que ninguno dependiera del anterior. Medido contra
 * producción, una llamada trivial al backend tarda ~547 ms: en serie es cerca de un
 * segundo y medio de espera que se puede colapsar al tiempo de la más lenta.
 *
 * `Promise.all` y no `allSettled`: si `/dashboard` falla, la página no tiene nada
 * que mostrar igual. Los otros dos degradan solos a lista vacía más abajo.
 *
 * Las métricas propias ya no se piden acá: se mudaron al Resumen con el resto de
 * los números sobre lo que se voló.
 */
async function getDashboardData() {
  // Los vuelos programados ya no se piden (3.12.0): nadie los usaba y se sacaron de la app.
  const [response, logbooksResponse] = await Promise.all([apiFetch("/dashboard"), apiFetch("/logbooks")]);

  if (response.status === 401) {
    console.log("Dashboard: 401 Unauthorized. Redirecting to logout...");
    redirect("/api/auth/logout?redirect=/login?expirada=1");
  }

  if (!response.ok) {
    // Nada de esto es "no hay": es "no pudimos preguntar". `unavailable` con
    // todas las secciones para que abajo nadie saque conclusiones de las listas
    // vacías. Ver `pilotStatus`.
    return {
      flights: [], aircraft: [], profile: null, packs: [],
      documents: [], logbooks: [] as Logbook[],
      transactions: [] as Transaction[], balance: 0,
      unavailable: ["profile", "aircraft", "flights", "packs", "transactions", "audit", "documents"],
    };
  }

  const data = await response.json();

  // Logbooks are not in the /dashboard payload yet; fetched alongside so the
  // totals on this page can include carried-forward hours.
  const logbooks: Logbook[] = logbooksResponse.ok ? await logbooksResponse.json() : [];

  return {
    logbooks,
    /**
     * Qué secciones del payload no se pudieron leer. El backend las nombra en vez
     * de mandar `[]` a secas: una consulta que falla y una tabla vacía llegaban
     * idénticas, y el semáforo le decía "no tenés certificado médico" a pilotos
     * que sí lo tienen cargado.
     */
    unavailable: (data.unavailable as string[]) || [],
    flights: data.flights || [],
    aircraft: data.aircraft || [],
    profile: (data.profile as Profile) || null,
    packs: (data.packs as FlightPack[]) || [],
    documents: (data.documents as PilotDocument[]) || [],
    // Son lo que hace posible mostrar cuánto salió cada vuelo. Ver `src/lib/costos.ts`.
    transactions: (data.transactions as Transaction[]) || [],
    /** Suma de las transacciones, calculada en el backend. Ver `SaldoCard`. */
    balance: typeof data.balance === "number" ? data.balance : 0,
  };
}

/**
 * El inicio contesta tres preguntas, y en este orden:
 *
 * 1. **¿Puedo volar hoy?** — el semáforo de RAAC 61.060 y el próximo vencimiento.
 * 2. **¿Cuánto me falta?** — el tracker de la PCA, o las horas totales si la
 *    licencia no va camino a la comercial.
 * 3. **¿Cuánto me queda?** — el saldo con la escuela, o las horas del pack.
 *
 * Y cierra con lo último que se voló. Todo lo demás que vivía acá —gráficos, heatmap,
 * récords, promedios, métricas propias— se mudó al Resumen, que es donde se va a
 * mirar lo que ya pasó; el clima, a "Preparar vuelo"; y la salud del libro, a la
 * pestaña Auditoría, que lleva el contador en la barra. Eran más de una docena de
 * bloques para alguien que abre la app a ver si puede volar el sábado.
 */
export default async function Dashboard() {
  const { flights: bitacora, aircraft, profile, packs, documents, logbooks, unavailable, transactions, balance } =
    await getDashboardData();

  const inicio = armarInicio(
    { bitacora: bitacora as Flight[], aircraft: aircraft as Aircraft[], profile, packs: packs as FlightPack[], documents: documents as PilotDocument[], logbooks, unavailable, transactions, balance },
    new Date()
  );
  const { alumno, pendientesDdjj, flights } = inicio;
  const disponible = (seccion: string) => !unavailable.includes(seccion);
  const documentosDisponibles = disponible("documents");
  const preparar = SECCIONES.find((x) => x.clave === "preparar");

  /*
    Desde la 3.14.0 el inicio es el mismo en la compu y en el teléfono (`InicioEscritorio`, que
    se acomoda a una columna): el hero que contesta "¿puedo volar hoy?" con las horas totales, el
    camino a la licencia, cuánto te queda, los últimos vuelos y la lista de chequeo. Debajo, lo que
    te pide algo y lo demás. La versión del teléfono de la 3.4.0 (tarjetas) se sacó.
  */
  return (
    <div className="flex flex-col gap-8 md:gap-10 animate-in fade-in slide-in-from-bottom-4 duration-1000 w-full">
      <InicioEscritorio
        nombre={inicio.nombre}
        estado={inicio.estado}
        carrera={inicio.carrera}
        licencia={inicio.licencia}
        queda={inicio.queda}
        fajas={inicio.fajas}
        chequeo={inicio.chequeo}
        hrefPreparar={preparar ? hrefDeSeccion(preparar) : "/dashboard/mapa/planilla"}
      />

      {/* Instalar la app: sólo en el teléfono y fuera de la app instalada. */}
      <div className="lg:hidden app:hidden empty:hidden">
        <InstalarVector />
      </div>

      {/* "¿Ya volaste?" — un plan de vuelo presentado cuya llegada estimada ya pasó
          (Federico, 2026-10-20). Por `Suspense`: lee los planes y nunca demora lo de arriba. */}
      <Suspense fallback={null}>
        <PlanesParaRegistrar vuelos={(bitacora as Flight[]).map((v) => ({ date: v.date, route: v.route }))} />
      </Suspense>

      {/* Aviones que se agregaron solos desde el libro importado, con matrícula y modelo (migración 059). */}
      {disponible("aircraft") && <AvionesIncompletos aviones={aircraft} />}

      {/* Vuelos que están en el CAD sin la declaración jurada (lo sabe la sincronización, 037):
          la DDJJ es lo único del CAD que Vector no hace, así que lo recuerda. */}
      <PendientesDdjj cuantos={pendientesDdjj} leido={leidoDelCad(profile?.cad_leido_at, new Date())} />

      {/* Desaparece solo cuando los cuatro pasos están hechos. `null` y no `false` en cada paso
          cuya consulta falló: el paso no se dibuja, en vez de pedirle al piloto que cargue algo
          que ya tiene (el 2026-08-17 una request perdió siete de ocho consultas). */}
      <PrimerosPasos
        estado={estadoOnboarding({
          profile,
          perfilDisponible: disponible("profile"),
          tieneCma: documentosDisponibles
            ? (documents as PilotDocument[]).some((d) => d.kind === "cma")
            : null,
          aeronaves: disponible("aircraft") ? aircraft.length : null,
          vuelos: disponible("flights") ? flights.length : null,
        })}
        alumno={alumno}
      />

      {/* Las novedades hablan del libro, la PCA y demás: al alumno no le aplican. */}
      {!alumno && <ChangelogNotice />}

      {/* "Tu red": la única tarjeta que no contesta una de las tres preguntas, por
          decisión de Federico. Chica, al final, y por `Suspense`: el feed es un viaje
          más al backend y nunca puede demorar el "¿puedo volar hoy?". */}
      <div className="empty:hidden">
        <Suspense fallback={null}>
          <TuRedInicio />
        </Suspense>
      </div>
    </div>
  );
}
