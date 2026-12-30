-- 064 — Los vuelos de alumno piloto en el libro de quien ya tiene la licencia (2026-12-30).
--
-- ANAC le indicó a un piloto cómo asentar las horas del curso de PPA cuando el libro ya está
-- foliado: los vuelos van adelante de todo y las horas se suman recién en la última hoja
-- foliada, en la columna "Aeroaplicador" testada. La planilla de la escuela trae fecha,
-- matrícula, horas y aterrizajes; no trae horarios.
--
--   { "desde_hoja": 3, "vuelos": [ { "fecha": "2025-03-01", "matricula": "LV-XXX",
--     "dc": 1.0, "vs": 0, "nav": 0, "aterrizajes": 2, "desde": null, "hasta": null } ] }
--
-- En `logbooks` y no en `flights`: en `flights` se cobrarían, irían a "Pasar al CAD", contarían
-- como piloto al mando y correrían la numeración de las hojas ya foliadas. Aparte de
-- `apertura_ppa`, que es del que todavía es alumno y deja de contar al rendir.
--
-- Aditiva: NULL para todos. Se carga a pedido, ningún endpoint la escribe.

alter table public.logbooks add column if not exists horas_alumno jsonb;
alter table public.logbooks drop constraint if exists logbooks_horas_alumno_objeto;
alter table public.logbooks add constraint logbooks_horas_alumno_objeto
  check (horas_alumno is null or (jsonb_typeof(horas_alumno) = 'object'
    and jsonb_typeof(horas_alumno -> 'vuelos') = 'array' and length(horas_alumno::text) < 40000));

comment on column public.logbooks.horas_alumno is
  'Vuelos de alumno piloto de la planilla de la escuela, asentados en el libro. Suman sólo al total de horas.';
