import raac from "@/data/raac/raac-91.json";

/** El texto vigente de la sección, para comprobar que la norma sigue diciendo lo que cita el código. */
export const RAAC_91_128 = () => (raac as { secciones: { seccion: string; texto: string }[] }).secciones.find((s) => s.seccion === "91.128")?.texto ?? "";
