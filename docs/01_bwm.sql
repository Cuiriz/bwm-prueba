-- =====================================================================
-- BWM · Bimbo Warehouse Management · base en Supabase (Postgres)
-- AECS-BWM-SQL-1.0-20261213 · © AECS
-- Fase 1: almacén de documentos del panel (igual que la nube de BWM 2.0),
-- usuarios con rol, bitácora de cambios. Todo protegido con RLS.
-- =====================================================================

-- ---------- usuarios / roles ----------
create table if not exists public.perfiles (
  id        uuid primary key references auth.users(id) on delete cascade,
  nombre    text not null default '',
  correo    text not null default '',
  rol       text not null default 'pendiente'
            check (rol in ('admin','captura','consulta','pendiente')),
  agencia   text not null default 'Puebla Sur',
  creado    timestamptz not null default now()
);
alter table public.perfiles enable row level security;

create or replace function public.mi_rol() returns text
language sql stable security definer set search_path = public as
$$ select coalesce((select rol from public.perfiles where id = auth.uid()), 'pendiente') $$;

create or replace function public.es_admin() returns boolean
language sql stable security definer set search_path = public as
$$ select public.mi_rol() = 'admin' $$;

create or replace function public.puede_leer() returns boolean
language sql stable security definer set search_path = public as
$$ select public.mi_rol() in ('admin','captura','consulta') $$;

create or replace function public.puede_escribir() returns boolean
language sql stable security definer set search_path = public as
$$ select public.mi_rol() in ('admin','captura') $$;

-- alta automática del perfil: el primer usuario es admin; los demás quedan pendientes
create or replace function public.alta_perfil() returns trigger
language plpgsql security definer set search_path = public as
$$
begin
  insert into public.perfiles (id, nombre, correo, rol)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'nombre', split_part(new.email,'@',1)),
          coalesce(new.email,''),
          case when exists (select 1 from public.perfiles where rol = 'admin') then 'pendiente' else 'admin' end)
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists trg_alta_perfil on auth.users;
create trigger trg_alta_perfil after insert on auth.users
  for each row execute function public.alta_perfil();

drop policy if exists "perfil propio o admin" on public.perfiles;
drop policy if exists "admin cambia perfiles" on public.perfiles;
create policy "perfil propio o admin" on public.perfiles for select to authenticated
  using (id = auth.uid() or public.es_admin());
create policy "admin cambia perfiles" on public.perfiles for update to authenticated
  using (public.es_admin()) with check (public.es_admin());
grant select, update on public.perfiles to authenticated;

-- ---------- documentos del panel ----------
-- path = 'coleccion/id' (dias/2026-12-11, paquetes/2026-12-11_0, motivos/…, ubic/F05, mapa/plano, config/ajustes)
create table if not exists public.bwm_docs (
  path        text primary key check (path ~ '^[a-z_]+/[^/]+$'),
  coleccion   text generated always as (split_part(path,'/',1)) stored,
  data        jsonb not null,
  updated_at  timestamptz not null default now(),
  updated_by  uuid default auth.uid()
);
create index if not exists bwm_docs_col on public.bwm_docs (coleccion, updated_at desc);
alter table public.bwm_docs enable row level security;

create or replace function public.bwm_docs_sello() returns trigger
language plpgsql as
$$ begin new.updated_at := now(); new.updated_by := auth.uid(); return new; end $$;
drop trigger if exists trg_bwm_docs_sello on public.bwm_docs;
create trigger trg_bwm_docs_sello before insert or update on public.bwm_docs
  for each row execute function public.bwm_docs_sello();

drop policy if exists "docs leer" on public.bwm_docs;
drop policy if exists "docs alta" on public.bwm_docs;
drop policy if exists "docs cambio" on public.bwm_docs;
drop policy if exists "docs baja" on public.bwm_docs;
create policy "docs leer"   on public.bwm_docs for select to authenticated using (public.puede_leer());
create policy "docs alta"   on public.bwm_docs for insert to authenticated
  with check (public.puede_escribir() and (coleccion not in ('mapa','config') or public.es_admin()));
create policy "docs cambio" on public.bwm_docs for update to authenticated
  using (public.puede_escribir() and (coleccion not in ('mapa','config') or public.es_admin()))
  with check (public.puede_escribir() and (coleccion not in ('mapa','config') or public.es_admin()));
create policy "docs baja"   on public.bwm_docs for delete to authenticated using (public.es_admin());
grant select, insert, update, delete on public.bwm_docs to authenticated;

-- ---------- bitácora (quién cambió qué y cuándo) ----------
create table if not exists public.bwm_bitacora (
  id        bigserial primary key,
  fecha     timestamptz not null default now(),
  usuario   uuid,
  accion    text not null,
  path      text not null
);
alter table public.bwm_bitacora enable row level security;
create or replace function public.bwm_bitacora_reg() returns trigger
language plpgsql security definer set search_path = public as
$$ begin
  insert into public.bwm_bitacora (usuario, accion, path)
  values (auth.uid(), lower(tg_op), coalesce(new.path, old.path));
  return null;
end $$;
drop trigger if exists trg_bwm_bitacora on public.bwm_docs;
create trigger trg_bwm_bitacora after insert or update or delete on public.bwm_docs
  for each row execute function public.bwm_bitacora_reg();
drop policy if exists "bitacora admin" on public.bwm_bitacora;
create policy "bitacora admin" on public.bwm_bitacora for select to authenticated using (public.es_admin());
grant select on public.bwm_bitacora to authenticated;

