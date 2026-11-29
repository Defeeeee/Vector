-- 060 — Peso y balanceo de cada avión (3.57.0).
--
-- Lo que el piloto copia del manual del avión: peso y brazo vacío, las estaciones de carga
-- (asientos, equipaje, combustible) con su brazo, los máximos y la envolvente del centro de
-- gravedad. Lo arma y lo lee el frontend (`lib/peso-balanceo.ts`); el backend sólo limita el
-- tamaño, como con `plan_vuelo`.
--
-- Aditiva y sin default: los aviones que ya existen quedan en NULL (sin datos cargados).

alter table public.aircraft
  add column if not exists peso_balanceo jsonb;
