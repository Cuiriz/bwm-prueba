-- =====================================================================
-- BWM · varias agencias en la misma base · AECS-BWM-SQL-2.0-20261214 · © AECS
-- Cada documento lleva su agencia en el id: 'dias/23659~2026-12-13'.
-- Cada usuario pertenece a una agencia; solo ve y escribe lo de su agencia.
-- El usuario "global" (Aarón) ve todas, crea agencias y nombra responsables.
-- =====================================================================

create table if not exists public.agencias (
  codigo  text primary key check (codigo ~ '^[0-9A-Za-z]{2,12}$'),
  nombre  text not null,
  creada  timestamptz not null default now()
);
alter table public.agencias enable row level security;
insert into public.agencias (codigo, nombre) values ('23659', 'Puebla Sur') on conflict (codigo) do nothing;

alter table public.perfiles add column if not exists global boolean not null default false;
alter table public.perfiles alter column agencia set default '';
update public.perfiles set agencia = '23659' where agencia in ('', 'Puebla Sur');
-- el primer responsable (el dueño del sistema) es global
update public.perfiles set global = true
  where id = (select id from public.perfiles where rol = 'admin' order by creado limit 1);

create or replace function public.mi_ag() returns text
language sql stable security definer set search_path = public as
$$ select coalesce((select agencia from public.perfiles where id = auth.uid()), '') $$;

create or replace function public.es_global() returns boolean
language sql stable security definer set search_path = public as
$$ select coalesce((select global from public.perfiles where id = auth.uid()), false) $$;

-- alta: el primer usuario es responsable global; los demás quedan pendientes en la agencia que escribieron
create or replace function public.alta_perfil() returns trigger
language plpgsql security definer set search_path = public as
$$
declare v_ag text := upper(trim(coalesce(new.raw_user_meta_data->>'agencia', '')));
begin
  if not exists (select 1 from public.agencias where codigo = v_ag) then v_ag := ''; end if;
  if not exists (select 1 from public.perfiles where rol = 'admin') then
    insert into public.perfiles (id, nombre, correo, rol, agencia, global)
    values (new.id, coalesce(new.raw_user_meta_data->>'nombre', split_part(new.email,'@',1)), coalesce(new.email,''),
            'admin', coalesce(nullif(v_ag,''), '23659'), true)
    on conflict (id) do nothing;
  else
    insert into public.perfiles (id, nombre, correo, rol, agencia)
    values (new.id, coalesce(new.raw_user_meta_data->>'nombre', split_part(new.email,'@',1)), coalesce(new.email,''),
            'pendiente', v_ag)
    on conflict (id) do nothing;
  end if;
  return new;
end $$;

-- agencias: todos los usuarios ven la lista; solo el global la cambia
drop policy if exists "agencias ver" on public.agencias;
drop policy if exists "agencias global" on public.agencias;
create policy "agencias ver" on public.agencias for select to authenticated using (true);
create policy "agencias global" on public.agencias for all to authenticated using (public.es_global()) with check (public.es_global());
grant select, insert, update, delete on public.agencias to authenticated;

-- perfiles: el responsable ve y aprueba a los de su agencia (y a los que aún no tienen agencia); el global, a todos
drop policy if exists "perfil propio o admin" on public.perfiles;
drop policy if exists "admin cambia perfiles" on public.perfiles;
create policy "perfil propio o admin" on public.perfiles for select to authenticated
  using (id = auth.uid() or public.es_global() or (public.es_admin() and agencia in (public.mi_ag(), '')));
create policy "admin cambia perfiles" on public.perfiles for update to authenticated
  using (public.es_global() or (public.es_admin() and agencia in (public.mi_ag(), '')))
  with check (public.es_global() or (public.es_admin() and agencia = public.mi_ag() and global = false));

-- documentos: la agencia va en el id
alter table public.bwm_docs add column if not exists ag text generated always as
  (case when position('~' in split_part(path,'/',2)) > 0 then split_part(split_part(path,'/',2),'~',1) else '' end) stored;
create index if not exists bwm_docs_ag on public.bwm_docs (ag, coleccion, updated_at desc);
-- lo que ya existe es de Puebla Sur
update public.bwm_docs set path = split_part(path,'/',1) || '/23659~' || split_part(path,'/',2)
  where position('~' in split_part(path,'/',2)) = 0;

drop policy if exists "docs leer" on public.bwm_docs;
drop policy if exists "docs alta" on public.bwm_docs;
drop policy if exists "docs cambio" on public.bwm_docs;
drop policy if exists "docs baja" on public.bwm_docs;
create policy "docs leer" on public.bwm_docs for select to authenticated
  using (public.puede_leer() and (ag = public.mi_ag() or public.es_global()));
create policy "docs alta" on public.bwm_docs for insert to authenticated
  with check (public.puede_escribir() and ag <> '' and (ag = public.mi_ag() or public.es_global())
              and (coleccion not in ('mapa','config') or public.es_admin()));
create policy "docs cambio" on public.bwm_docs for update to authenticated
  using (public.puede_escribir() and (ag = public.mi_ag() or public.es_global()) and (coleccion not in ('mapa','config') or public.es_admin()))
  with check (public.puede_escribir() and ag <> '' and (ag = public.mi_ag() or public.es_global())
              and (coleccion not in ('mapa','config') or public.es_admin()));
create policy "docs baja" on public.bwm_docs for delete to authenticated
  using (public.es_admin() and (ag = public.mi_ag() or public.es_global()));

select (select count(*) from public.bwm_docs) as docs,
       (select count(*) from public.bwm_docs where ag = '23659') as docs_sur,
       (select string_agg(correo||':'||rol||':'||agencia||':'||global, ', ') from public.perfiles) as usuarios;
