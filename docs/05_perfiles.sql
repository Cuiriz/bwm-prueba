-- =====================================================================
-- BWM · perfiles Control y Ayudante · AECS-BWM-SQL-1.5-20261216 · © AECS
-- Se puede ejecutar más de una vez. No borra ni cambia datos.
--   admin     todo
--   control   ve el ticket, captura incidencias y marca la ruta como certificada
--   ayudante  certifica por renglón y captura incidencias
--   (control y ayudante leen solo lo que necesitan y solo escriben captura, cert y barras)
--   captura / consulta  quedan igual que antes
-- =====================================================================
begin;

alter table public.perfiles drop constraint if exists perfiles_rol_check;
alter table public.perfiles add constraint perfiles_rol_check
  check (rol in ('admin','control','ayudante','captura','consulta','pendiente'));

create or replace function public.puede_leer() returns boolean
language sql stable security definer set search_path = public as
$$ select public.mi_rol() in ('admin','control','ayudante','captura','consulta') $$;

-- sin control ni ayudante: lo suyo se limita por colección, abajo
create or replace function public.puede_escribir() returns boolean
language sql stable security definer set search_path = public as
$$ select public.mi_rol() in ('admin','captura') $$;

create or replace function public.puede_leer_doc(p_path text) returns boolean
language sql stable security definer set search_path = public as
$$ select public.puede_leer() and (public.mi_rol() not in ('control','ayudante')
     or (split_part(p_path,'/',1) in ('dias','paquetes','captura','cert','barras','ubic','mapa','motivos','config')
         and p_path !~ '^config/[^~]*~app_')) $$;

create or replace function public.puede_escribir_doc(p_path text) returns boolean
language sql stable security definer set search_path = public as
$$ select case public.mi_rol()
     when 'admin' then true
     when 'ayudante' then split_part(p_path,'/',1) in ('captura','cert','barras')
     when 'control' then split_part(p_path,'/',1) in ('captura','cert','barras')
     else public.puede_escribir() and split_part(p_path,'/',1) not in ('mapa','config') end $$;

drop policy if exists "docs leer" on public.bwm_docs;
drop policy if exists "docs alta" on public.bwm_docs;
drop policy if exists "docs cambio" on public.bwm_docs;
create policy "docs leer" on public.bwm_docs for select to authenticated
  using (public.puede_leer_doc(path) and (ag = public.mi_ag() or public.es_global()));
create policy "docs alta" on public.bwm_docs for insert to authenticated
  with check (public.puede_escribir_doc(path) and ag <> '' and (ag = public.mi_ag() or public.es_global()));
create policy "docs cambio" on public.bwm_docs for update to authenticated
  using (public.puede_escribir_doc(path) and (ag = public.mi_ag() or public.es_global()))
  with check (public.puede_escribir_doc(path) and ag <> '' and (ag = public.mi_ag() or public.es_global()));

commit;

select 'Perfiles Control y Ayudante activos' as resultado;
