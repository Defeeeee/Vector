import { describe, expect, it } from "vitest";
import { horarioSimple, nombrePropio, notamSimple } from "./notam-simple";

/** Los textos son NOTAM reales de la descarga del país del 2026-11-29. */
const s = (t: string) => notamSimple(t);

describe("los cierres", () => {
  it("una pista cerrada con días puntuales, en hora argentina", () => {
    const n = s("RWY 05/23 CLSD WIP MAINT 02,04,11,16,18,23 AND 30 0430-0830");
    expect(n).toMatchObject({ tipo: "pista", titulo: "Pista 05/23 cerrada por obras de mantenimiento", relevante: true });
    expect(n?.horario).toBe("Los días 2, 4, 11, 16, 18, 23 y 30, de 01:30 a 05:30 (hora argentina).");
  });
  it("con excepciones y horario diario que empieza de noche", () => {
    const n = s("RWY 11/29 CLSD WIP MAINT EXC HUM AND STATE FLT DLY 0330-0900");
    expect(n?.detalle).toEqual(["Salvo vuelos humanitarios y de Estado."]);
    expect(n?.horario).toBe("Todos los días, de 00:30 a 06:00 (hora argentina).");
  });
  it("el aeródromo, con su nombre adelante", () => {
    expect(s("AD RANCHOS/LA IGUALDAD -RAI- CLSD")?.titulo).toBe("Aeródromo cerrado");
    expect(s("AD LOBOS -BOS- RWY 10/28 CLSD")?.titulo).toBe("Pista 10/28 cerrada");
    expect(s("AD CLSD EXC SAR HUM SAN COOR TEL 2966477341")?.detalle).toEqual(["Salvo vuelos sanitarios, humanitarios y de búsqueda y salvamento."]);
  });
  it("una calle de rodaje entre dos lugares no es la pista cerrada", () => {
    const n = s("TWY G BTN TWY D AND RWY 11/29 CLSD WIP MAINT");
    expect(n).toMatchObject({ tipo: "rodaje", titulo: "Calle de rodaje G cerrada por obras de mantenimiento", detalle: ["Entre la calle D y la pista 11/29."] });
  });
  it("el umbral desplazado y la pista resbaladiza", () => {
    expect(s("DTHR 17 MOV 660M RWY AVBL 740M")).toMatchObject({ titulo: "Umbral de la 17 desplazado 660 m", detalle: ["Quedan 740 m de pista disponibles."] });
    expect(s("RWY 25 FM PROGR 0+280 TO PROGR 0+780 RWY SLIPPERY WHEN WET")?.detalle).toEqual(["Entre las progresivas 0+280 y 0+780."]);
  });
});

describe("los horarios", () => {
  it("dos tandas de días no se leen a medias", () => {
    expect(s("RWY 01/19 LTD ONLY TO TAX WIP MAINT 08, 11, 13, 15, 18 AND 20 1200-230009, 10, 12, 14, 16, 17 AND 19 1630-2300")).toMatchObject({
      horario: null,
      horarioSinLeer: true,
    });
  });
  it("los números de un nivel no son días", () => {
    expect(horarioSimple("PJE WILL TAKE PLACE IN RIO GALLEGOS F) GND G) FL120 0800-0300")).toBeNull();
  });
  it("si cambiaría el día en Argentina, queda en UTC", () => {
    expect(horarioSimple("TWY X CLSD 03, 04 AND 05 0100-0500")).toBe("Los días 3, 4 y 5, de 01:00 a 05:00 UTC.");
  });
  it("días de la semana, de sol a sol y las 24 horas", () => {
    expect(horarioSimple("AD HR SER SUN MON WED AND FRI 1000-2359 TUE THU AND SAT 0800-2359")).toBe(
      "Domingo, lunes, miércoles y viernes, de 07:00 a 21:00; martes, jueves y sábado, de 05:00 a 21:00 (hora argentina).",
    );
    expect(horarioSimple("GND-FL100 FRI-SAT AND SUN SR-SS")).toBe("Viernes, sábado y domingo, de sol a sol.");
    expect(horarioSimple("PJE GND FL120 DLY SR-SS")).toBe("Todos los días, de sol a sol.");
    expect(horarioSimple("AD HR SER H24")).toBe("Las 24 horas.");
    expect(horarioSimple("PARAGLIDING F) GND G) FL070 DLY 1200-SS")).toBe("Todos los días, de 09:00 a la puesta del sol (hora argentina).");
  });
  it("varios rangos por día", () => {
    expect(horarioSimple("SAR 66 FL415 UNL DLY 1130-1330 1500-1700 AND 1800-2000")).toBe(
      "Todos los días, de 08:30 a 10:30, de 12:00 a 14:00 y de 15:00 a 17:00 (hora argentina).",
    );
  });
  it("con meses no se adivina", () => {
    expect(s("TWR CLSD NOV 20 25 26 30, DEC 01 Y 02 1100-1700")).toMatchObject({ titulo: "Torre cerrada", horario: null, horarioSinLeer: true });
  });
});

describe("lo demás", () => {
  it("obstáculos: altura, luz y la superficie", () => {
    expect(s("OBST ERECTED LGT ANTENNA 342719.34S/0583507,37W 14M")).toMatchObject({ titulo: "Obstáculo: una antena de 14 m de alto" });
    expect(s("OBST ERECTED LGT ANTENNA 342719.34S/0583507,37W 14M")?.detalle[0]).toBe("Tiene luz.");
    const doz = s("OBST ANTENNA COORD GEO 325147S/0684833W ELEV 759M AMSL AFFECTS INNER HORIZONTAL SFC 10M");
    expect(doz?.titulo).toBe("Obstáculo: una antena con la punta a 759 m sobre el nivel del mar");
    expect(s("OBST MOBILE CRANE ERECTED COORD GEO 245032S0652848W HGT 25M DLY 1100-2200")?.titulo).toBe("Obstáculo: una grúa móvil de 25 m de alto");
  });
  it("radioayudas, ATIS y luces", () => {
    expect(s("VOR/DME RCU FREQ 114.2MHZ CH89X U/S")).toMatchObject({ titulo: "El VOR/DME (RCU, 114.20 MHz, canal 89X) fuera de servicio", relevante: true });
    expect(s("ILS/LOC 108.7 MHZ RWY 35 U/S")).toMatchObject({ titulo: "El localizador del ILS de la 35 (108.70 MHz) fuera de servicio", relevante: false });
    expect(s("ATIS USHUAIA 127, 80 MHZ U/S")?.titulo).toBe("El ATIS (127.80 MHz) fuera de servicio");
    expect(s("REDL RWY 02/20 U/S WIP MAINT")?.titulo).toBe("Luces de borde de la pista 02/20 fuera de servicio por obras de mantenimiento");
    expect(s("TRANSMISSOMETER RVR RWY 05 U/S")?.titulo).toBe("El medidor de visibilidad (RVR) de la 05 fuera de servicio");
  });
  it("combustible", () => {
    expect(s("JET A-1 NO AVBL")?.titulo).toBe("Sin JET A-1");
    expect(s("FUEL NOT AVBL")?.titulo).toBe("Sin combustible");
    expect(s("FUEL HR SER DLY 1000-2200")).toMatchObject({ titulo: "Horario del combustible", horario: "Todos los días, de 07:00 a 19:00 (hora argentina)." });
  });
  it("una actividad: qué, dónde, hasta qué altura", () => {
    const n = s(
      "PJE WILL TAKE PLACE IN AD ESPERANZA -SANTA FE- COORD GEO 312824S/0605043W RDO 2NM AFFECTS TMA PARANA AND AWY W8 GND FL 120 DLY SR-SS",
    );
    expect(n?.titulo).toBe("Lanzamiento de paracaidistas");
    expect(n?.detalle.slice(0, 2)).toEqual(["En Esperanza (Santa Fe), en un radio de 2 NM.", "Desde el suelo hasta FL120."]);
    const drones = s("FLT UA EN OPERATIVO DE SEGURIDAD SE REALIZARA EN TRES ARROYOS -BUENOS AIRES- COORD GEO 382315S/0601938W Y RDO DE 21NM NO AFECTA ESPACIO AEREO CONTROLADO GND 1500FT AGL");
    expect(drones?.detalle).toContain("No afecta espacio aéreo controlado.");
    expect(drones?.detalle[0]).toBe("En Tres Arroyos (Buenos Aires), en un radio de 21 NM.");
  });
  it("lo de los IFR y del AIP se marca como no relevante para un VFR", () => {
    expect(s("IN IAC RNP RWY 25 IN MNM VIS TABLE LNAV/VNAV WHERE IT SAYS 1600M, IT MUST SAY 1600M RVR 1600M.")).toMatchObject({ tipo: "carta", relevante: false });
    expect(s("CHECK LIST A LAST PUBLICATIONS AIRAC AIP AMDT 01/2026")).toMatchObject({ tipo: "aip", relevante: false });
    expect(s("RFFS DOWNGRADED TO CAT 6")).toMatchObject({ titulo: "Servicio de bomberos en categoría 6", relevante: false });
  });
  it("lo que no reconoce no lo inventa", () => {
    expect(s("MADHEL APP NO DISPONIBLE SE INFORMA QUE LOS DATOS DE LA APP MADHEL NO RESULTAN VALIDOS")).toBeNull();
    expect(s("")).toBeNull();
  });
  it("los nombres con sus tildes", () => {
    expect(nombrePropio("CANADA DE GOMEZ")).toBe("Cañada de Gómez");
    expect(nombrePropio("LAD 2902 DON KATY")).toBe("LAD 2902 Don Katy");
  });
});
