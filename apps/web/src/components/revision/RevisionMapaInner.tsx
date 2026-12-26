"use client";

import { useEffect, useRef } from "react";
import L from "leaflet";
import "leaflet/dist/leaflet.css";
import { TILES_OPCIONES, TILES_URL } from "@/lib/mapa-tiles";
import { anclaDePunto, anclaDeTramo, nombreCorto, numerados, rumbo, type Ancla, type RevisionPublica } from "@/lib/revision";

/**
 * El mapa de `/revisar/[token]`: la ruta en magenta con el rumbo de cada tramo, y los comentarios con su número.
 * Tocar un punto, un tramo o cualquier lugar lo elige para comentar (`onElegir`). Los mismos tiles y el mismo
 * filtro oscuro que `/seguir` (`SeguimientoMapaInner`).
 */
const MAGENTA = "#ff4fd8";
const CIAN = "#38bdf8";
const escapar = (t: string) => t.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);
const etiqueta = "!bg-transparent !border-0 !shadow-none !text-white !font-mono !text-[11px] !font-bold before:!hidden";
const SOMBRA = "text-shadow:0 0 3px #000,0 0 3px #000,0 0 6px #000";

export default function RevisionMapaInner({ revision, elegida, onElegir }: { revision: RevisionPublica; elegida: Ancla | null; onElegir: (a: Ancla) => void }) {
  const contenedor = useRef<HTMLDivElement>(null);
  const mapaRef = useRef<L.Map | null>(null);
  const capas = useRef<{ ruta: L.LayerGroup; notas: L.LayerGroup; elegida: L.LayerGroup } | null>(null);
  const alElegir = useRef(onElegir);
  useEffect(() => {
    alElegir.current = onElegir;
  });

  useEffect(() => {
    const el = contenedor.current;
    if (!el) return;
    const mapa = L.map(el, { zoomControl: false, attributionControl: false, zoomSnap: 0.25 });
    L.control.attribution({ prefix: false, position: "bottomright" }).addTo(mapa);
    L.control.zoom({ position: "topright" }).addTo(mapa);
    L.tileLayer(TILES_URL, TILES_OPCIONES).addTo(mapa);
    mapa.setView([-34.6, -58.4], 8);
    mapa.on("click", (e) => alElegir.current({ texto: null, lat: e.latlng.lat, lon: e.latlng.lng }));
    capas.current = { ruta: L.layerGroup().addTo(mapa), notas: L.layerGroup().addTo(mapa), elegida: L.layerGroup().addTo(mapa) };
    mapaRef.current = mapa;
    const observador = new ResizeObserver(() => mapa.invalidateSize({ pan: false }));
    observador.observe(el);
    return () => {
      observador.disconnect();
      mapa.remove();
      mapaRef.current = null;
      capas.current = null;
    };
  }, []);

  const datos = revision.datos;
  useEffect(() => {
    const mapa = mapaRef.current, c = capas.current;
    if (!mapa || !c) return;
    c.ruta.clearLayers();
    const elegir = (a: Ancla | null) => (e: L.LeafletMouseEvent) => {
      L.DomEvent.stopPropagation(e);
      if (a) alElegir.current(a);
    };
    datos.tramos.forEach((t, i) => {
      const linea: L.LatLngTuple[] = [datos.puntos[i], datos.puntos[i + 1]].map((p) => [p.lat, p.lon]);
      L.polyline(linea, { color: MAGENTA, weight: 4, opacity: 0.95, interactive: false }).addTo(c.ruta);
      // La que se toca, ancha y transparente: con el dedo no se le acierta a una línea de 4 px.
      L.polyline(linea, { color: "#000", weight: 26, opacity: 0 })
        .on("click", elegir(anclaDeTramo(datos, i)))
        .bindTooltip(`<span style="${SOMBRA}">${rumbo(t.rumbo)}</span>`, { permanent: true, direction: "center", className: etiqueta })
        .addTo(c.ruta);
    });
    for (const p of datos.puntos) {
      L.circleMarker([p.lat, p.lon], { radius: 8, color: MAGENTA, weight: 3, fillColor: "#fff", fillOpacity: 1 })
        .on("click", elegir(anclaDePunto(p)))
        .bindTooltip(`<span style="${SOMBRA}">${escapar(nombreCorto(p))}</span>`, { permanent: true, direction: "top", offset: [0, -8], className: etiqueta })
        .addTo(c.ruta);
    }
    if (datos.puntos.length) mapa.fitBounds(L.latLngBounds(datos.puntos.map((p) => [p.lat, p.lon])), { padding: [56, 56], maxZoom: 12, animate: false });
  }, [datos]);

  useEffect(() => {
    const c = capas.current;
    if (!c) return;
    c.notas.clearLayers();
    for (const n of numerados(revision.comentarios)) {
      if (n.lat === null || n.lon === null) continue;
      const fondo = n.resuelto_at ? "#52606d" : CIAN;
      L.marker([n.lat, n.lon], {
        interactive: false,
        keyboard: false,
        icon: L.divIcon({
          className: "",
          iconSize: [24, 24],
          iconAnchor: [-2, 26],
          html: `<span style="display:flex;width:24px;height:24px;align-items:center;justify-content:center;border-radius:12px 12px 12px 2px;background:${fondo};color:#06121f;font:700 12px ui-monospace,monospace">${n.numero}</span>`,
        }),
      }).addTo(c.notas);
    }
  }, [revision.comentarios]);

  useEffect(() => {
    const c = capas.current;
    if (!c) return;
    c.elegida.clearLayers();
    if (elegida) L.circleMarker([elegida.lat, elegida.lon], { radius: 16, color: CIAN, weight: 3, fill: false, interactive: false }).addTo(c.elegida);
  }, [elegida]);

  return <div ref={contenedor} className="leaflet-container mapa-oscuro absolute inset-0" />;
}
