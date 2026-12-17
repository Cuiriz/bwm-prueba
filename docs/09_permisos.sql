-- BWM 3.0 · 09 · Permisos que solo estaban en pantalla · v1.0 · © AECS
-- 1) Un administrador de agencia ya no puede quitarle el acceso al dueño (administrador general).
-- 2) El aviso "Seguridad interna" solo lo leen Seguridad, supervisor, captura, administrador y quien lo mandó.
-- 3) Las incidencias: corregirlas o borrarlas, solo quien las capturó o el administrador; integrarlas, quien tiene ese permiso.
-- Requiere 01 a 08. Se puede correr más de una vez. No borra ni cambia documentos.
drop policy if exists "admin cambia perfiles" on public.perfiles;
create policy "admin cambia perfiles" on public.perfiles for update to authenticated
  using (public.es_global() or (public.es_admin() and agencia in (public.mi_ag(), '') and global = false))
  with check (public.es_global() or (public.es_admin() and agencia = public.mi_ag() and global = false));

drop policy if exists "docs leer" on public.bwm_docs;
create policy "docs leer" on public.bwm_docs for select to authenticated
  using (public.puede_leer_doc(path) and (ag = public.mi_ag() or public.es_global())
         and (coleccion <> 'avisos' or coalesce(data->>'tipo','') <> 'seguridad'
              or data->>'uid' = auth.uid()::text or public.mi_rol() in ('admin','supervisor','captura','vigilancia')));

create or replace function public.bwm_captura_regla() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare r text; n text; d jsonb; k text; mio boolean;
begin
  if new.path not like 'captura/%' or auth.uid() is null then return new; end if;
  if tg_op = 'INSERT' then
    if exists (select 1 from public.bwm_docs where path = new.path) then return new; end if; -- ya existe: lo resuelve la rama de cambio
    new.data := new.data || jsonb_build_object('uid', auth.uid()); return new;
  end if;
  r := public.mi_rol(); if r = 'admin' then
    if old.data ? 'uid' then new.data := new.data || jsonb_build_object('uid', old.data->'uid'); end if; return new; end if;
  select nombre into n from public.perfiles where id = auth.uid();
  -- las anteriores a esta regla no traen uid: se comparan por nombre
  mio := case when old.data ? 'uid' then old.data->>'uid' = auth.uid()::text else coalesce(old.data->>'quien','') <> '' and old.data->>'quien' = n end;
  d := old.data;
  if mio then
    d := new.data || case when old.data ? 'uid' then jsonb_build_object('uid', old.data->'uid') else '{}'::jsonb end;
    if r not in ('ayudante','supervisor','captura') then -- control y sanidad no marcan integradas
      foreach k in array array['resuelta','resolvio','resuelto'] loop
        if old.data ? k then d := jsonb_set(d, array[k], old.data->k); else d := d - k; end if;
      end loop;
    end if;
  elsif r in ('ayudante','supervisor','captura') then
    foreach k in array array['resuelta','resolvio','resuelto','hist'] loop
      if new.data ? k then d := jsonb_set(d, array[k], new.data->k); end if;
    end loop;
  end if;
  new.data := d; return new;
end $$;
drop trigger if exists trg_bwm_captura_regla on public.bwm_docs;
create trigger trg_bwm_captura_regla before insert or update on public.bwm_docs for each row execute function public.bwm_captura_regla();
notify pgrst, 'reload schema';
