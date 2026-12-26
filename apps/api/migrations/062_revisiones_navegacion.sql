-- 062 — Que el instructor revise la navegación (2026-12-26).
--
-- Desde el Mapa de la app, el alumno manda la navegación que preparó con un link. Quien lo abre, **sin
-- cuenta** (el instructor no tiene por qué tener Vector), la ve en un mapa y comenta un punto, un tramo o un
-- lugar cualquiera; el alumno corrige y manda otra versión por el mismo link.
--
-- Qué hay y qué no (invariante 14, en espíritu): el nombre de pila, la ruta con sus cuentas, el **tipo** de
-- avión y lo que escriban. **Nunca** la matrícula ni nada de la bitácora. No es una aprobación: "visto" dice que
-- alguien con el link la miró, con el nombre que esa persona escribió. Nadie verifica quién es.
--
-- El token es el secreto del link (192 bits, como el de `seguimientos_en_vivo`). Vence a los 30 días de la
-- última versión y `grabador_adsb.py` borra las vencidas; el alumno la borra cuando quiere y el link muere ahí.
--
-- RLS: el dueño ve y borra lo suyo. **Crear, cambiar y comentar lo hace sólo el backend** (service role), después de
-- validar el token o que la revisión sea del que pide: con permiso para escribir la fila, un alumno podría ponerse
-- solo el "visto por" de su instructor. `anon` no tiene acceso a nada.
--
-- Aditiva: dos tablas nuevas. Se puede volver a correr. Ninguna agregación las lee.

create table if not exists public.revisiones_navegacion (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  token       text not null unique check (length(token) >= 32),
  nombre      text not null check (length(nombre) between 1 and 40),
  -- La ruta con lo calculado (`DatosNavegacion` en `services/revisiones.py`).
  datos       jsonb not null check (jsonb_typeof(datos) = 'object' and length(datos::text) <= 40000),
  nota        text not null default '' check (length(nota) <= 500),
  version     integer not null default 1 check (version between 1 and 500),
  -- De la versión de ahora: mandar otra lo borra.
  visto_at    timestamptz,
  visto_por   text check (length(visto_por) between 1 and 40),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  vence_at    timestamptz not null default (now() + interval '30 days')
);

create index if not exists revisiones_navegacion_user_idx on public.revisiones_navegacion (user_id, updated_at desc);
create index if not exists revisiones_navegacion_vence_idx on public.revisiones_navegacion (vence_at);

create table if not exists public.revision_comentarios (
  id           uuid primary key default gen_random_uuid(),
  revision_id  uuid not null references public.revisiones_navegacion(id) on delete cascade,
  autor        text not null check (autor in ('alumno', 'revisor')),
  nombre       text not null check (length(nombre) between 1 and 40),
  texto        text not null check (length(texto) between 1 and 600),
  -- De qué habla: "BENAVIDEZ", "SADF → BENAVIDEZ" o nada. Y dónde, si se tocó el mapa.
  ancla        text check (length(ancla) between 1 and 60),
  lat          double precision check (lat between -90 and 90),
  lon          double precision check (lon between -180 and 180),
  version      integer not null,
  resuelto_at  timestamptz,
  created_at   timestamptz not null default now(),
  check ((lat is null) = (lon is null))
);

create index if not exists revision_comentarios_revision_idx on public.revision_comentarios (revision_id, created_at);

alter table public.revisiones_navegacion enable row level security;
alter table public.revision_comentarios enable row level security;

drop policy if exists "revisiones_select_propias" on public.revisiones_navegacion;
drop policy if exists "revisiones_delete_propias" on public.revisiones_navegacion;
create policy "revisiones_select_propias" on public.revisiones_navegacion
  for select using (auth.uid() = user_id);
create policy "revisiones_delete_propias" on public.revisiones_navegacion
  for delete using (auth.uid() = user_id);

drop policy if exists "revision_comentarios_select_propios" on public.revision_comentarios;
create policy "revision_comentarios_select_propios" on public.revision_comentarios
  for select using (exists (
    select 1 from public.revisiones_navegacion r where r.id = revision_id and r.user_id = auth.uid()
  ));

revoke all on table public.revisiones_navegacion from anon;
revoke all on table public.revision_comentarios from anon;
revoke insert, update on table public.revisiones_navegacion from authenticated;
revoke insert, update, delete on table public.revision_comentarios from authenticated;

comment on table public.revisiones_navegacion is
  'Navegación que un alumno manda a revisar por un link sin cuenta (token). Sin matrícula ni bitácora. "Visto" no es una aprobación. Vence a los 30 días.';
comment on table public.revision_comentarios is
  'Comentarios de una revisión. Los escribe sólo el backend con el service role. El nombre del revisor es el que escribió: nadie lo verifica.';

-- ---------------------------------------------------------------------------
-- Verificación.
-- ---------------------------------------------------------------------------
-- select tablename, count(*) from pg_policies where tablename in ('revisiones_navegacion','revision_comentarios') group by 1;  -- 2 y 1
-- select has_table_privilege('anon', 'public.revisiones_navegacion', 'select');            -- false
-- select has_table_privilege('authenticated', 'public.revision_comentarios', 'insert');   -- false
-- select has_table_privilege('authenticated', 'public.revisiones_navegacion', 'update');  -- false
