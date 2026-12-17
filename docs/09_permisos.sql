-- BWM 3.0 · 09 · Permisos que solo estaban en pantalla · v1.1 · © AECS
-- 1) Un administrador de agencia ya no puede quitarle el acceso al dueño (administrador general).
-- 2) El aviso "Seguridad interna" solo lo leen Seguridad, supervisor, captura, administrador y quien lo mandó.
-- 3) Las incidencias: corregirlas o borrarlas, solo quien las capturó o el administrador; integrarlas, quien tiene ese permiso.
-- 4) Control, Ayudante y Sanidad reciben el día y el catálogo SIN precios: la base los quita antes de mandarlos.
-- 5) Quien no ha entrado con cuenta no puede ejecutar ninguna función ni tiene permisos sobre las tablas.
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
-- 4) día y catálogo sin precios
create or replace function public.bwm_sin_precio_filas(filas jsonb) returns jsonb language plpgsql immutable set search_path to 'public' as $$
declare h int; cols int[];
begin
  if jsonb_typeof(filas) <> 'array' then return filas; end if;
  select min(o) into h from jsonb_array_elements(filas) with ordinality x(r,o)
    where o <= 15 and jsonb_typeof(r) = 'array' and exists (select 1 from jsonb_array_elements_text(r) c where c ~* '^\s*(ruta|[ií]tem|c[oó]digo sku|sku|producto)\s*$');
  if h is null then return filas; end if;
  select array_agg(o::int) into cols from jsonb_array_elements_text(filas->(h-1)) with ordinality c(t,o) where t ~* '(precio|valor|importe|costo|monto|\$)' and t !~* 'ventas|vendedor';
  if cols is null then return filas; end if;
  return (select jsonb_agg(case when o > h and jsonb_typeof(r) = 'array'
      then (select coalesce(jsonb_agg(case when k = any(cols) then '0'::jsonb else v end order by k),'[]'::jsonb) from jsonb_array_elements(r) with ordinality y(v,k)) else r end order by o)
    from jsonb_array_elements(filas) with ordinality x(r,o));
end $$;

create or replace function public.bwm_sin_precio_cat(c jsonb) returns jsonb language sql immutable set search_path to 'public' as
$$ select coalesce((select jsonb_object_agg(key, case when jsonb_typeof(value) = 'array' and jsonb_array_length(value) > 4 then jsonb_set(value,'{4}','0') else value end) from jsonb_each(case when jsonb_typeof(c) = 'object' then c else '{}'::jsonb end)),'{}'::jsonb) $$;

create or replace function public.bwm_op(p_tipo text, p_f text default '') returns text language plpgsql stable security definer set search_path to 'public' as $$
declare a text := public.mi_ag(); d jsonb; t text; n int;
begin
  if public.mi_rol() not in ('control','ayudante','sanidad') or coalesce(a,'') = '' then raise exception 'sin permiso' using errcode = '42501'; end if;
  if p_tipo = 'dia' then
    if p_f !~ '^\d{4}-\d{2}-\d{2}$' then return null; end if;
    select (data->>'n')::int into n from public.bwm_docs where path = 'dias/'||a||'~'||p_f;
    select string_agg(b.data->>'t','' order by g.i) into t from generate_series(0,coalesce(n,0)-1) g(i) join public.bwm_docs b on b.path = 'paquetes/'||a||'~'||p_f||'_'||g.i;
    if t is null then return null; end if;
    d := t::jsonb;
    d := d || jsonb_build_object('cat', public.bwm_sin_precio_cat(d->'cat'));
    if jsonb_typeof(d->'extras') = 'array' then
      d := d || jsonb_build_object('extras', (select coalesce(jsonb_agg(case when x ? 'filas' then x || jsonb_build_object('filas', public.bwm_sin_precio_filas(x->'filas')) else x end order by o),'[]'::jsonb) from jsonb_array_elements(d->'extras') with ordinality e(x,o)));
    end if;
    if jsonb_typeof(d->'inc') = 'array' then
      d := d || jsonb_build_object('inc', (select coalesce(jsonb_agg(case when jsonb_typeof(x) = 'array' and jsonb_array_length(x) > 10 then jsonb_set(x,'{10}','0') else x end order by o),'[]'::jsonb) from jsonb_array_elements(d->'inc') with ordinality e(x,o)));
    end if;
    return d::text;
  elsif p_tipo = 'cat' then
    select data into d from public.bwm_docs where path = 'config/'||a||'~catalogo'; if d is null then return null; end if;
    return (d || jsonb_build_object('cat', public.bwm_sin_precio_cat((d->>'cat')::jsonb)::text))::text;
  elsif p_tipo = 'ivy' then
    select (data->>'p')::jsonb into d from public.bwm_docs where path = 'config/'||a||'~ivy'; if d is null then return null; end if;
    return (select coalesce(jsonb_object_agg(key, case when jsonb_typeof(value) = 'array' and jsonb_array_length(value) > 1 then jsonb_set(value,'{1}','0') else value end),'{}'::jsonb) from jsonb_each(d))::text;
  end if;
  return null;
end $$;

create or replace function public.puede_leer_doc(p_path text) returns boolean language sql stable security definer set search_path to 'public' as
$$ select case
     when public.mi_rol() = 'vendedor' then public.doc_de_mi_ruta(p_path) or p_path ~ '^avisos/[^~]*~[0-9]+_TODOS_'
     when public.mi_rol() = 'vigilancia' then split_part(p_path,'/',1) = 'avisos' or p_path ~ '^config/[^~]*~ajustes$'
     when public.mi_rol() in ('sanidad','control','ayudante') then split_part(p_path,'/',1) in ('dias','captura','cert','barras','ubic','mapa','motivos','config','inv','avisos','chat') and p_path !~ '^config/[^~]*~(app_|catalogo$|ivy$)'
     else public.puede_leer() end $$;

-- 5) sin cuenta no se ejecuta ni se toca nada
do $$ declare f record; si boolean; begin
  for f in select p.oid::regprocedure g from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f' loop
    -- quien tiene cuenta conserva justo lo que ya podía; lo que estaba cerrado sigue cerrado
    si := has_function_privilege('authenticated', f.g::oid, 'execute');
    execute format('revoke execute on function %s from public, anon', f.g);
    if si then execute format('grant execute on function %s to authenticated', f.g); end if;
  end loop; end $$;
revoke execute on function public.alta_perfil(), public.bwm_bitacora_reg(), public.bwm_docs_sello(), public.bwm_avisos_sello(), public.bwm_captura_regla(), public.bwm_sin_precio_filas(jsonb), public.bwm_sin_precio_cat(jsonb) from authenticated;
revoke all on public.perfiles, public.agencias, public.bwm_bitacora, public.bwm_docs, public.invitaciones from anon;
revoke truncate, references, trigger on public.perfiles, public.agencias, public.bwm_bitacora, public.bwm_docs, public.invitaciones from authenticated;
notify pgrst, 'reload schema';
