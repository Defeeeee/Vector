-- 061 — Los iPhone y iPad de cada piloto, para los avisos push nativos (APNs).
--
-- Hasta acá los avisos salían sólo como push web (VAPID, `suscripciones_push` de la 021 y
-- `tracker_suscripciones` de la 056). La app de iOS registra el token que le da Apple y el
-- backend le manda lo mismo que al navegador (`services/apns.py`), con el mismo texto
-- (invariante 14: nunca datos de la bitácora) y la `url` de la web para abrir la pantalla.
--
-- - `token`: el device token de APNs en hexadecimal. Es de un dispositivo y una instalación, no
--   de una persona: si en ese iPhone entra otra cuenta, el registro lo pasa a ésa (con el
--   service role, como `suscripciones_push`).
-- - `entorno`: `sandbox` (la app instalada desde Xcode, Debug) o `produccion` (TestFlight y el
--   App Store). Un token de un entorno no sirve en el otro.
-- - `bundle`: para qué app es (el `apns-topic`). Hoy sólo `ar.vectoraero.ios`.
-- - `last_seen_at`: la app lo vuelve a registrar en cada arranque; sirve para limpiar los viejos.
--
-- Un token que APNs rechaza (410, BadDeviceToken, Unregistered) lo borra el backend al mandar.
-- Aditiva: una tabla nueva, nada de lo que existe cambia.

create table if not exists public.dispositivos_apns (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  token         text not null unique check (token ~ '^[0-9a-f]{64,200}$'),
  entorno       text not null check (entorno in ('sandbox', 'produccion')),
  bundle        text not null default 'ar.vectoraero.ios' check (bundle ~ '^[A-Za-z0-9.-]{1,100}$'),
  created_at    timestamptz not null default now(),
  last_seen_at  timestamptz not null default now()
);
create index if not exists dispositivos_apns_user_idx on public.dispositivos_apns (user_id);

-- Cada uno ve y borra sólo lo suyo. El alta y el envío van con el service role (que no pasa
-- por el RLS): el alta tiene que poder sacarle el token a la cuenta que estaba antes en ese
-- dispositivo, y el envío lee los dispositivos de otro (a quién se le avisa).
alter table public.dispositivos_apns enable row level security;
create policy "dispositivos_apns_select_propios" on public.dispositivos_apns
  for select to authenticated using (auth.uid() = user_id);
create policy "dispositivos_apns_insert_propios" on public.dispositivos_apns
  for insert to authenticated with check (auth.uid() = user_id);
create policy "dispositivos_apns_delete_propios" on public.dispositivos_apns
  for delete to authenticated using (auth.uid() = user_id);

-- Sin `anon` y sin update de nadie más que el service role: el proyecto da permisos por
-- defecto a los dos roles y el RLS es la única otra barrera (ver la 051 y la 054).
revoke all on table public.dispositivos_apns from anon;
revoke update on table public.dispositivos_apns from authenticated;
