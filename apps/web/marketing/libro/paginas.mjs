/**
 * El texto y el orden de "Vector, entero". Cada frase sale de lo que la app hace hoy:
 * si cambiás una función, cambiá la frase. Las pantallas son de la demo (Lucía Ferrari no existe).
 */

/** Capítulos: son los puntos de la ruta que se ve al pie. */
export const CAPITULOS = [
  { id: "inicio", nombre: "Inicio" },
  { id: "bitacora", nombre: "Bitácora" },
  { id: "preparar", nombre: "Preparar" },
  { id: "volar", nombre: "Volar" },
  { id: "ios", nombre: "iPhone y iPad" },
  { id: "pilotos", nombre: "Pilotos" },
  { id: "publico", nombre: "Sin cuenta" },
  { id: "debajo", nombre: "Por debajo" },
];

const OSM = "Mapa © OpenStreetMap";
const OSM_AIP = "Mapa © OpenStreetMap. Cartas: AIP Argentina (ANAC)";

export const PAGINAS = [
  { tipo: "portada" },
  {
    tipo: "momentos",
    titulo: "Antes de volar, en el aire y después de aterrizar.",
    texto: "Vector es la bitácora digital del piloto argentino. Empezó por el libro de vuelo y hoy acompaña el vuelo entero.",
    momentos: [
      { img: "t-inicio", t: "Antes", d: "Te dice si podés volar hoy, cuánto te falta y cuánto te queda." },
      { img: "t-volar", t: "En el aire", d: "Dónde estás, qué sigue y con quién hablás." },
      { img: "t-vuelos", t: "Después", d: "El vuelo en tu libro, con el formato que pide ANAC." },
    ],
  },
  {
    tipo: "cifras",
    titulo: "Hecho acá, con las fuentes de acá.",
    cifras: [
      ["741", "aeródromos argentinos que andan sin señal"],
      ["63", "espacios aéreos dibujados desde el texto del AIP"],
      ["379", "preguntas del examen teórico de PPA"],
      ["49", "oficinas ARO/AIS para mandar tu plan de vuelo"],
      ["7", "widgets para el iPhone y el iPad"],
      ["2.400", "pruebas automáticas, y contando, antes de cada publicación"],
    ],
  },
  { tipo: "ruta", titulo: "La ruta de este libro" },

  // ── Inicio ──────────────────────────────────────────────────────────────
  {
    tipo: "capitulo", cap: "inicio", img: "d-inicio",
    titulo: "Inicio",
    texto: "Una pantalla con tus horas totales y tres respuestas.",
    lista: ["¿Puedo volar hoy?", "¿Cuánto me falta para la licencia?", "¿Cuántas horas me quedan en el pack?", "Tus últimos vuelos"],
  },
  {
    tipo: "grande", cap: "inicio", img: "d-registrar", tel: "t-registrar",
    titulo: "Un vuelo, cargado en segundos.",
    texto: "Ponés salida, llegada y horarios. Vector arma el desglose que pide el libro.",
    lista: ["Redondeo a décimas como en el papel", "Local o travesía, según la distancia", "Aterrizajes sugeridos por lo que vio el ADS-B", "Tarifa y tasas propias para un vuelo", "Un formulario más simple para el alumno"],
  },
  {
    tipo: "grande", cap: "inicio", img: "d-hangar",
    titulo: "El Hangar guarda todo lo tuyo.",
    texto: "Tu licencia, tus aviones, tus vencimientos. Y si ya venís con un libro lleno, Vector lo lee.",
    lista: ["Importa tu libro desde un PDF, fotos o una planilla", "Coteja cada hoja con los totales de su pie", "Nada se carga sin que lo confirmes", "Avisos de CMA, repaso y experiencia reciente", "Tus datos se descargan cuando quieras"],
  },
  {
    tipo: "grande", cap: "inicio", img: "d-buscador",
    titulo: "Preguntale.",
    texto: "Con ⌘K encontrás un vuelo, un aeródromo o una pantalla. Y si es una pregunta, contesta el copiloto.",
    citas: ["¿Cuántas horas de noche tengo?", "¿Cómo está San Fernando para salir ahora?", "¿Qué dice la RAAC de llevar pasajeros?"],
    lista: ["Lee tu bitácora, el clima y la RAAC 61 y 91", "Cita la sección de donde lo sacó", "También atiende por WhatsApp"],
  },

  // ── Bitácora ────────────────────────────────────────────────────────────
  {
    tipo: "capitulo", cap: "bitacora", img: "d-vuelos",
    titulo: "Bitácora",
    texto: "Todos tus vuelos, ordenados como en el libro y fáciles de encontrar.",
    lista: ["Vuelos", "Resumen", "Gastos", "Tu mapa y Tu año", "Firmas y libro en PDF", "Pasar al CAD", "Auditoría"],
  },
  {
    tipo: "sangrada", cap: "bitacora", img: "d-repasar", ancla: "der", nota: OSM,
    titulo: "Volvé a ver tu vuelo.",
    texto: "Si el ADS-B vio tu avión, el recorrido aparece solo en el vuelo y se reproduce minuto a minuto.",
    lista: ["Hora, altura, velocidad y rumbo", "Perfil de altura para tocar y saltar", "Una imagen lista para compartir"],
  },
  {
    tipo: "doble", cap: "bitacora", imgs: ["d-resumen", "d-resumen-mas"],
    titulo: "Tus horas, miradas de todos lados.",
    texto: "Al mando, de noche, bajo capota, por avión, por hora del día. El desglose de ANAC ya sumado.",
  },
  {
    tipo: "mosaico", cap: "bitacora", img: "d-tu-mapa", tels: ["t-tu-ano", "t-tu-mapa"], nota: OSM,
    titulo: "Todo lo que volaste, en un mapa.",
    texto: "Cada aeródromo y cada ruta de tu carrera. Y en Tu año, el resumen en historias a pantalla completa, para compartir.",
  },
  {
    tipo: "sangrada", cap: "bitacora", img: "d-firmas", ancho: 1000,
    titulo: "Tu libro sale en PDF, con la hoja de siempre.",
    texto: "El frente y el dorso de cada hoja, con las firmas en su lugar.",
    lista: ["La firma sale de una foto y se limpia sola", "Instructores y autoridades, con sus sellos", "Constancias pegadas al vuelo que corresponde", "Ves la hoja antes de imprimirla"],
  },
  {
    tipo: "trio", cap: "bitacora",
    titulo: "Los papeles, al día.",
    items: [
      { img: "d-cad", t: "Pasar al CAD", d: "Lleva tus vuelos al CAD de ANAC y marca lo que no coincide. Vector nunca ve tu contraseña." },
      { img: "d-auditoria", t: "Auditoría", d: "Busca superposiciones, duplicados y totales que no cierran." },
      { img: "d-gastos", t: "Gastos", d: "Packs, saldo y cuánto te sale la hora." },
    ],
  },

  // ── Preparar ────────────────────────────────────────────────────────────
  {
    tipo: "capitulo", cap: "preparar", img: "d-mapa", ancho: 1150, nota: OSM,
    titulo: "Preparar",
    texto: "Escribís la ruta o la tocás en el mapa. El resto se va completando.",
    lista: ["Mapa", "Cartas del AIP", "Meteo y NOTAM", "Plan de vuelo", "Aeródromos", "Planilla de navegación", "Peso y balanceo", "Checklists y herramientas"],
  },
  {
    tipo: "sangrada", cap: "preparar", img: "d-carta-ruta", nota: OSM_AIP,
    titulo: "Las cartas del AIP, abajo de tu ruta.",
    texto: "En ruta inferior, en ruta superior y las VFR de Baires y Córdoba, ubicadas sobre el mapa.",
    lista: ["Se ven de noche, como el resto", "Las de tu ruta se guardan para volar sin señal", "Espacios aéreos y corredores VFR, por capas", "Los procedimientos visuales de Morón"],
  },
  {
    tipo: "sangrada", cap: "preparar", img: "d-briefing", nota: OSM,
    titulo: "El briefing está adentro del mapa.",
    texto: "Meteo y NOTAM de cada punto de la ruta, con la pista que conviene y lo que hay que mirar.",
    lista: ["METAR y TAF ya leídos", "NOTAM en palabras simples, con el original", "Con quién hablás en cada tramo", "Se baja en PDF, igual que la piernera"],
  },
  {
    tipo: "grande", cap: "preparar", img: "d-plan", tel: "t-plan",
    titulo: "El plan de vuelo, casilla por casilla.",
    texto: "El formulario de EANA, revisado mientras lo llenás. Lo firmás y sale por mail a la oficina ARO.",
    lista: ["Tu avión y tu ruta ya vienen cargados", "Te avisa cuando la oficina contesta", "Demora, cambio y cancelación desde el mismo plan", "Al volver, el plan se convierte en vuelo"],
  },
  {
    tipo: "sangrada", cap: "preparar", img: "d-plan-vientos",
    titulo: "A qué altura conviene ir.",
    texto: "El viento pronosticado de 1.500 a 9.500 pies, para tu ruta y a tu hora.",
    lista: ["Velocidad, tiempo y combustible por altitud", "Cuenta el ascenso", "Marca los niveles VFR de tu derrota", "Al costado, los NOTAM que te tocan en horario"],
  },
  {
    tipo: "doble", cap: "preparar", imgs: ["d-aerodromo", "d-notam"],
    titulo: "Cada aeródromo, ya leído.",
    texto: "Clima en grande, viento contra cada pista, frecuencias y NOTAM que se entienden. Se busca hasta con una frase: «con 100LL a menos de 100 millas de San Fernando».",
  },
  {
    tipo: "doble", cap: "preparar", imgs: ["d-planilla", "d-peso"],
    titulo: "Las cuentas, hechas.",
    texto: "La planilla de navegación con rumbos, tiempos y combustible, lista para imprimir. Y el peso y balanceo con los datos que copiás de tu manual, al despegue y al aterrizaje.",
  },
  {
    tipo: "grande", cap: "preparar", img: "d-herramientas", tel: "t-checklist",
    titulo: "Lo que siempre termina haciendo falta.",
    texto: "Las calculadoras de cabina y las checklists de tu avión, para tildar en tierra y en vuelo.",
    lista: ["Viento cruzado, combustible y altitud", "Base de nubes, planeo y conversor", "Piernera con cronómetros", "Las checklists las cargás vos, en texto"],
  },

  // ── Volar ───────────────────────────────────────────────────────────────
  {
    tipo: "capitulo", cap: "volar", img: "d-volar", nota: OSM,
    titulo: "Volar",
    texto: "El mismo mapa, ahora con vos adentro.",
    lista: ["Próximo punto, rumbo y tiempo", "La frecuencia que sigue", "Aviso antes de entrar a un espacio aéreo", "Tráfico cercano", "Modo noche y bloqueo de toques"],
  },
  {
    tipo: "trio", cap: "volar", nota: OSM,
    titulo: "Todo a mano, sin salir del mapa.",
    items: [
      { img: "d-volar-piernera", t: "Piernera", d: "Se escribe con el dedo o con el lápiz: ATIS, pista, transponder." },
      { img: "d-volar-checklist", t: "Checklist", d: "La de tu avión, con lo tildado a la vista." },
      { img: "d-volar-destino", t: "Destino", d: "Pista, torre y clima del lugar al que vas." },
    ],
  },
  {
    tipo: "sangrada", cap: "volar", img: "d-seguir", nota: OSM,
    titulo: "Tu familia sabe cuándo llegás.",
    texto: "Mandás un link y te siguen en vivo, sin cuenta y sin instalar nada.",
    lista: ["Dónde estás, cuánto falta y a qué hora llegás", "El clima del destino en palabras simples", "Aviso al despegar y al aterrizar", "Si tu teléfono se queda sin señal, sigue con ADS-B"],
  },
  {
    tipo: "grande", cap: "volar", img: "d-compartir", tel: "t-tracker",
    titulo: "Vector Tracker, la app de los que esperan en casa.",
    texto: "Invitás a alguien una sola vez y después elegís qué vuelo ve cada uno.",
    lista: ["Se entra con Google", "Un aviso cuando le compartís un vuelo", "La matrícula aparece sólo si vos querés", "Vive en tracker.vectoraero.ar"],
  },

  // ── iPhone y iPad ───────────────────────────────────────────────────────
  {
    tipo: "capitulo-ios", cap: "ios", tableta: "p-mapa", telefono: "i-inicio",
    titulo: "iPhone y iPad",
    texto: "Una app nativa, pensada para la cabina. Hoy en desarrollo.",
  },
  {
    tipo: "telefonos", cap: "ios", tels: ["i-mapa", "i-capas", "i-carta"], nota: "Mapa: Apple Maps. Cartas: AIP Argentina (ANAC)",
    titulo: "Un solo mapa para preparar y volar.",
    texto: "La ruta en magenta, las capas que elijas y la carta cuando la querés.",
    lista: ["La ruta se edita con el dedo, en tierra y en vuelo", "Categoría de vuelo, viento, nubes y terreno", "GPS en segundo plano"],
  },
  {
    tipo: "telefonos", cap: "ios", tels: ["i-plan", "i-navlog", "i-perfil"],
    titulo: "¿Salgo?",
    texto: "Junta tu habilitación, el sol, el combustible, el clima y los NOTAM a la hora de pasar. Te muestra qué está bien y qué mirar. La decisión es tuya.",
    lista: ["Navegación tramo por tramo, con viento", "Terreno y espacios aéreos de costado", "Alternativa y mínimos personales"],
  },
  {
    tipo: "telefonos", cap: "ios", tels: ["i-volar", "i-volar-datos"], nota: "Mapa: Apple Maps",
    titulo: "En vuelo, lo justo.",
    texto: "Una banda fina con lo importante. Si querés más, se abre.",
    lista: ["El aeródromo más cercano, a un toque", "Circuito de tránsito, cuándo bajar y hasta dónde planeás", "Avisos por voz", "Lo volado contra lo planeado, al terminar", "El vuelo en la pantalla bloqueada"],
  },
  {
    tipo: "mosaico", cap: "ios", img: "d-revisar", tels: ["i-examen", "i-revision"], nota: OSM,
    titulo: "Para aprender a navegar.",
    texto: "Hacés la navegación a mano, como en el examen, y la app te dice qué error cometiste. Después se la mandás a tu instructor, que la comenta sobre el mapa sin crear una cuenta.",
  },
  {
    tipo: "tableta", cap: "ios", img: "p-navlog", tel: "i-aerodromo",
    titulo: "Y todo lo demás, también nativo.",
    texto: "Aeródromos, bitácora, plan de vuelo, hangar, red, tracker y firmas.",
    grupos: [
      ["Siete widgets", "¿Puedo volar hoy? · Camino a la licencia · Vencimientos · Lo que te queda · Tus horas · Tus vuelos · Clima del aeródromo"],
      ["Siri y Centro de Control", "Volar y Registrar, sin buscar la app"],
      ["iPad", "La ruta de un lado, el mapa del otro"],
    ],
  },

  // ── Pilotos ─────────────────────────────────────────────────────────────
  {
    tipo: "capitulo", cap: "pilotos", img: "d-red",
    titulo: "Pilotos",
    texto: "Una red para contar el vuelo a gente que entiende de qué hablás.",
    lista: ["Red", "Actividad", "Buscar pilotos", "Publicar", "Perfil con tu @"],
  },
  {
    tipo: "mosaico", cap: "pilotos", img: "d-perfil", tels: ["t-red", "t-perfil"],
    titulo: "Mostrás lo que elegís.",
    texto: "Un vuelo entra en una publicación sólo si lo adjuntás, con los datos que prendés. La matrícula no sale nunca. Tu perfil arranca privado.",
  },

  // ── Sin cuenta ──────────────────────────────────────────────────────────
  {
    tipo: "capitulo", cap: "publico", img: "d-portada",
    titulo: "Sin cuenta",
    texto: "Lo que cualquiera puede abrir, sin registrarse.",
    lista: ["La portada", "Guías con sus fuentes", "El examen teórico de PPA", "Un vuelo en vivo", "Una navegación para revisar", "Un perfil público"],
  },
  {
    tipo: "doble", cap: "publico", imgs: ["d-examen", "d-guias"],
    titulo: "Para el que recién empieza.",
    texto: "Las 379 preguntas del banco de ANAC para practicar por materia, con sus figuras. Y guías que explican la norma citando de dónde sale cada cosa.",
  },

  // ── Por debajo ──────────────────────────────────────────────────────────
  {
    tipo: "telefonos", cap: "debajo", tels: ["t-mapa", "t-aerodromo", "t-hangar"], nota: OSM,
    titulo: "Se instala y anda sin señal.",
    texto: "En un aeroclub sin una raya de señal, Vector abre igual.",
    lista: ["741 aeródromos y el mapa entero, guardados", "Las cartas de tu ruta, si las guardaste", "Un vuelo registrado sin red espera y se sube solo", "Siempre dice de qué hora es lo que ves", "Se actualiza sola, sin cortarte lo que escribís"],
  },
  { tipo: "solo", cap: "debajo", titulo: "Mientras vos no mirás." },
  { tipo: "fuentes", cap: "debajo", titulo: "De dónde sale cada dato." },
  { tipo: "reglas", cap: "debajo", titulo: "Lo que Vector cuida.",
    reglas: [
      ["No inventa.", "Si un dato no se pudo leer, dice que no lo sabe. Nunca un «podés volar» a ciegas."],
      ["Cita la norma.", "Lo reglamentario se escribe contra la RAAC y se muestra la sección."],
      ["Decidís vos.", "Vector muestra qué encontró. Salir o quedarse es del piloto."],
      ["Tu bitácora es tuya.", "Nada se publica solo, y te la llevás entera cuando quieras."],
      ["No ve tu clave de ANAC.", "Los vuelos pasan al CAD con tu sesión, en tu navegador."],
      ["Se prueba antes de salir.", "Si una versión falla al publicarse, vuelve sola a la anterior."],
    ] },
  { tipo: "indice", titulo: "Todo, uno por uno" },
  { tipo: "cierre" },
];
