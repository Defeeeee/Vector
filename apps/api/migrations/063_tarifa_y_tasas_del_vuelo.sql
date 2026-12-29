-- La tarifa y las tasas propias de un vuelo (2026-12-28).
--
-- El cobro salía siempre de `aircraft.cost_per_hour`, un solo número por avión. Hay vuelos con
-- otro precio (una promoción, otra escuela, un avión prestado) y con tasas de aeródromo.
--
-- `tarifa_hora` en null: se cobra la del avión, como siempre. En 0: la hora no se cobra.
-- `tasas`: se suman enteras, sin descuento.

alter table public.flights
  add column if not exists tarifa_hora numeric check (tarifa_hora >= 0),
  add column if not exists tasas numeric check (tasas >= 0);

comment on column public.flights.tarifa_hora is
  'Precio por hora de este vuelo, en pesos. Null: el del avión (aircraft.cost_per_hour).';
comment on column public.flights.tasas is
  'Tasas de este vuelo, en pesos. Se suman al cobro, fuera del descuento.';
