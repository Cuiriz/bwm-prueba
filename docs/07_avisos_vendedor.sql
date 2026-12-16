-- BWM 3.0 · 07 · Avisos, chat y perfil Vendedor · v1.0 · © AECS
-- avisos/ y chat/: todos los perfiles de la agencia. Vendedor: solo su ruta (rutas/…) y los avisos de su ruta; nada más.
-- Requiere 01 a 06. Se puede correr más de una vez. No toca documentos.
alter table public.perfiles add column if not exists ruta text not null default '';
alter table public.perfiles drop constraint if exists perfiles_rol_check;
alter table public.perfiles add constraint perfiles_rol_check check (rol in ('admin','control','ayudante','captura','consulta','vendedor','supervisor','sanidad','gerente','pendiente'));
alter table public.invitaciones add column if not exists ruta text not null default '';
alter table public.invitaciones drop constraint if exists invitaciones_rol_check;
alter table public.invitaciones add constraint invitaciones_rol_check check (rol in ('control','ayudante','captura','consulta','vendedor','supervisor','sanidad','gerente') and (rol <> 'vendedor' or ruta ~ '^[A-Za-z0-9]{1,12}$'));

create or replace function public.mi_ruta() returns text language sql stable security definer set search_path to 'public' as
$$ select coalesce((select ruta from public.perfiles where id = auth.uid()), '') $$;

-- avisos/<ag>~<tiempo>_<ruta>_<azar>   rutas/<ag>~<fecha>_<ruta>
create or replace function public.doc_de_mi_ruta(p_path text) returns boolean language sql stable security definer set search_path to 'public' as
$$ select public.mi_ruta() <> '' and split_part(p_path,'/',1) in ('avisos','rutas') and split_part(split_part(p_path,'~',2),'_',2) = public.mi_ruta() $$;

create or replace function public.puede_leer() returns boolean language sql stable security definer set search_path to 'public' as
$$ select public.mi_rol() in ('admin','captura','consulta','control','ayudante','supervisor','sanidad','gerente','vendedor') $$;

create or replace function public.puede_leer_doc(p_path text) returns boolean language sql stable security definer set search_path to 'public' as
$$ select case public.mi_rol()
     when 'vendedor' then public.doc_de_mi_ruta(p_path) or p_path ~ '^avisos/[^~]*~[0-9]+_TODOS_'
     when 'sanidad' then split_part(p_path,'/',1) in ('dias','paquetes','captura','cert','barras','ubic','mapa','motivos','config','inv','avisos','chat') and p_path !~ '^config/[^~]*~app_'
     when 'control' then split_part(p_path,'/',1) in ('dias','paquetes','captura','cert','barras','ubic','mapa','motivos','config','inv','avisos','chat') and p_path !~ '^config/[^~]*~app_'
     when 'ayudante' then split_part(p_path,'/',1) in ('dias','paquetes','captura','cert','barras','ubic','mapa','motivos','config','inv','avisos','chat') and p_path !~ '^config/[^~]*~app_'
     else public.puede_leer() end $$;

create or replace function public.puede_escribir_doc(p_path text) returns boolean language sql stable security definer set search_path to 'public' as
$$ select case public.mi_rol()
     when 'admin' then true
     when 'ayudante' then split_part(p_path,'/',1) in ('captura','cert','barras','avisos','chat')
     when 'control' then split_part(p_path,'/',1) in ('captura','cert','barras','avisos','chat')
     when 'supervisor' then split_part(p_path,'/',1) in ('captura','cert','barras','avisos','chat')
     when 'sanidad' then split_part(p_path,'/',1) in ('captura','barras','avisos','chat')
     when 'gerente' then split_part(p_path,'/',1) in ('avisos','chat')
     when 'consulta' then split_part(p_path,'/',1) in ('avisos','chat')
     when 'vendedor' then split_part(p_path,'/',1) = 'avisos' and public.doc_de_mi_ruta(p_path)
     else public.puede_escribir() and split_part(p_path,'/',1) not in ('mapa','config') end $$;

-- rutas que tienen vendedor (para publicarles solo lo suyo)
create or replace function public.rutas_con_vendedor() returns setof text language sql stable security definer set search_path to 'public' as
$$ select distinct ruta from public.perfiles where rol = 'vendedor' and ruta <> '' and agencia = public.mi_ag() and public.puede_escribir() $$;

drop function if exists public.invitar(text,text,text);
create or replace function public.invitar(p_rol text, p_nombre text default '', p_agencia text default '', p_ruta text default '') returns text
language plpgsql security definer set search_path to 'public' as $$
declare a text := coalesce(nullif(upper(trim(p_agencia)),''), public.mi_ag()); l text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; b bytea; c text := ''; i int;
begin
  if not public.es_admin() then raise exception 'Solo el administrador puede invitar'; end if;
  if a <> public.mi_ag() and not public.es_global() then raise exception 'Solo puedes invitar a tu agencia'; end if;
  if (select count(*) from public.invitaciones where agencia = a and usado is null and vence > now()) >= 300 then raise exception 'Hay demasiados códigos sin usar; borra algunos'; end if;
  b := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid());
  i := 0;
  while length(c) < 8 loop
    if i not in (6,8,22,24) and get_byte(b,i) < 248 then c := c || substr(l, get_byte(b,i) % 31 + 1, 1); end if;
    i := i + 1;
    if i >= 32 then b := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()); i := 0; end if;
  end loop;
  insert into public.invitaciones(codigo,agencia,rol,nombre,creado_por,vence,ruta)
  values (c,a,p_rol,left(trim(coalesce(p_nombre,'')),60),auth.uid(),now()+interval '7 days',case when p_rol='vendedor' then trim(coalesce(p_ruta,'')) else '' end);
  return c;
end $$;
create or replace function public.invitacion_aplicar(p_uid uuid, p_codigo text) returns boolean
language plpgsql security definer set search_path to 'public' as $$
declare v public.invitaciones;
begin
  if not exists (select 1 from public.perfiles where id = p_uid and rol = 'pendiente') then return false; end if;
  update public.invitaciones set usado = now(), usado_por = p_uid
   where codigo = regexp_replace(upper(coalesce(p_codigo,'')),'[^A-Z0-9]','','g') and usado is null and vence > now() returning * into v;
  if v.codigo is null then return false; end if;
  update public.perfiles set rol = v.rol, agencia = v.agencia, ruta = v.ruta where id = p_uid;
  return true;
end $$;
revoke all on function public.invitar(text,text,text,text) from public, anon;
revoke all on function public.invitacion_aplicar(uuid,text) from public, anon, authenticated;
revoke all on function public.rutas_con_vendedor() from public, anon;
grant execute on function public.invitar(text,text,text,text) to authenticated;
grant execute on function public.rutas_con_vendedor() to authenticated;

-- el vendedor no baja las plantillas de Excel
drop policy if exists "bwm plantillas ver" on storage.objects;
create policy "bwm plantillas ver" on storage.objects for select to authenticated
  using (bucket_id = 'bwm-plantillas' and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol not in ('pendiente','vendedor')));
-- chat y avisos auditables: autor y hora los pone el servidor; el mensaje no se edita ni se borra (90 días); el administrador solo puede ocultar, con su nombre
create or replace function public.bwm_avisos_sello() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare c text := split_part(coalesce(new.path, old.path),'/',1); n text; k text; d jsonb; m1 int; m10 int; md int;
begin
  if c not in ('chat','avisos') or auth.uid() is null then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then
    if to_timestamp(coalesce((old.data->>'t')::numeric,0)) > now() - interval '90 days' then raise exception 'Los mensajes se conservan 90 días'; end if;
    return old;
  end if;
  select nombre into n from public.perfiles where id = auth.uid();
  if tg_op = 'INSERT' then
    if exists (select 1 from public.bwm_docs where path = new.path) then return new; end if; -- ya existe: lo resuelve la rama de cambio
    new.data := jsonb_strip_nulls(new.data - 'oc' - 'rep' - 'toma' - 'cierra') || jsonb_build_object('por', coalesce(n,''), 'uid', auth.uid(), 'rol', public.mi_rol(), 't', floor(extract(epoch from now())));
    if new.data->>'tipo' = 'anuncio' and not public.es_admin() then raise exception 'Solo el administrador pone anuncios'; end if;
    -- topes por persona para que nadie lo sature (los cuenta el servidor, no la pantalla)
    k := coalesce(new.data->>'tipo','');
    select count(*) filter (where (data->>'t')::numeric > extract(epoch from now()) - 60),
           count(*) filter (where (data->>'t')::numeric > extract(epoch from now()) - 600), count(*) into m1, m10, md
      from public.bwm_docs where ag = split_part(split_part(new.path,'/',2),'~',1) and coleccion = c and updated_at > now() - interval '24 hours'
       and data->>'uid' = auth.uid()::text and (c = 'chat' or (coalesce(data->>'tipo','') = 'cert') = (k = 'cert'))
       and (c = 'chat' or (coalesce(data->>'tipo','') in ('emergencia','seguridad')) = (k in ('emergencia','seguridad')));
    if c = 'chat' and m1 >= 10 then raise exception 'Espera un minuto: son máximo 10 mensajes por minuto'; end if;
    if c = 'chat' and md >= 200 then raise exception 'Llegaste a 200 mensajes en 24 horas'; end if;
    if c = 'avisos' and k = 'cert' and m10 >= 60 then raise exception 'Espera unos minutos: demasiados avisos'; end if;
    if c = 'avisos' and k in ('emergencia','seguridad') and m1 >= 5 then raise exception 'Ya mandaste 5 avisos en un minuto. Llama al 911 o a seguridad'; end if;
    if c = 'avisos' and k not in ('cert','emergencia','seguridad') and m10 >= 5 then raise exception 'Espera unos minutos: ya mandaste 5 avisos en 10 minutos'; end if;
    if length(coalesce(new.data->>'x','')) > 600 then raise exception 'Mensaje demasiado largo'; end if;
    return new;
  end if;
  d := old.data;
  if d->>'tipo' = 'anuncio' and not public.es_admin() then new.data := d; return new; end if;
  if c = 'chat' then
    if public.es_admin() and new.data ? 'oc' and not (d ? 'oc') then d := d || jsonb_build_object('oc', jsonb_build_object('por', n, 't', floor(extract(epoch from now())), 'm', left(coalesce(new.data->'oc'->>'m',''),120))); end if;
    if new.data ? 'rep' and not (d ? 'rep') then d := d || jsonb_build_object('rep', jsonb_build_object('por', n, 't', floor(extract(epoch from now())))); end if;
  else
    foreach k in array array['toma','cierra'] loop
      if new.data ? k and not (d ? k) and not (public.mi_rol() = 'vendedor' and k = 'toma') then d := d || jsonb_build_object(k, jsonb_build_object('por', n, 't', floor(extract(epoch from now())))); end if;
    end loop;
  end if;
  new.data := d; return new;
end $$;
drop trigger if exists trg_bwm_avisos_sello on public.bwm_docs;
create trigger trg_bwm_avisos_sello before insert or update or delete on public.bwm_docs for each row execute function public.bwm_avisos_sello();
notify pgrst, 'reload schema';
