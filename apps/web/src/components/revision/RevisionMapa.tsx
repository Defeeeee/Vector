"use client";

import dynamic from "next/dynamic";

/** Leaflet toca `window`: sólo en el navegador. */
const RevisionMapa = dynamic(() => import("./RevisionMapaInner"), {
  ssr: false,
  loading: () => <div className="absolute inset-0 bg-carbon" />,
});

export default RevisionMapa;
