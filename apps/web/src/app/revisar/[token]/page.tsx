import type { Metadata } from "next";
import { notFound } from "next/navigation";
import RevisarNavegacion from "@/components/revision/RevisarNavegacion";
import { apiFetch } from "@/lib/api";
import type { RevisionPublica } from "@/lib/revision";
import { tokenValido } from "@/lib/seguimiento";

/**
 * La navegación que un alumno le manda a su instructor: `/revisar/<token>`, desde el Mapa de la app (migración
 * 062 del backend). **Se abre sin cuenta** y siempre como anónimo, con las mismas reglas que `/seguir/<token>`:
 * la vista previa no dice de quién es ni adónde va, `noindex`, y un link que no existe, venció o se borró es un
 * 404. Un backend caído no es "no existe": tira, y lo agarra `src/app/error.tsx`.
 */
export const metadata: Metadata = {
  title: "Una navegación para revisar | Vector",
  description: "Mirá la navegación y dejá tus comentarios.",
  robots: { index: false, follow: false },
  openGraph: { title: "Una navegación para revisar", description: "Mirá la navegación y dejá tus comentarios.", siteName: "Vector", locale: "es_AR", type: "website" },
};

export const dynamic = "force-dynamic";

export default async function RevisarPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  if (!tokenValido(token)) notFound();
  const res = await apiFetch(`/publico/revisiones/${token}`, { cache: "no-store" }, { anonimo: true });
  if (res.status === 404) notFound();
  if (!res.ok) throw new Error(`La navegación no se pudo leer (${res.status}).`);
  return <RevisarNavegacion token={token} inicial={(await res.json()) as RevisionPublica} />;
}
