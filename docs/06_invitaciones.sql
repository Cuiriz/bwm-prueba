-- BWM 3.0 · 06 · Códigos de invitación (alta sin depender del correo) · v1.0 · © AECS
-- El administrador crea un código de un solo uso con el perfil ya elegido. Quien se registra con él entra de inmediato.
-- Se puede correr más de una vez. No toca documentos ni usuarios existentes.
create table if not exists public.invitaciones(
  codigo text primary key,
  agencia text not null references public.agencias(codigo),
  rol text not null check (rol in ('control','ayudante','captura','consulta')),
  nombre text not null default '',
  creado_por uuid, creado timestamptz not null default now(), vence timestamptz not null,
  usado_por uuid, usado timestamptz);
alter table public.invitaciones enable row level security;
revoke all on public.invitaciones from anon, authenticated, public;
grant select, delete on public.invitaciones to authenticated;
drop policy if exists "invitaciones ver" on public.invitaciones;
create policy "invitaciones ver" on public.invitaciones for select to authenticated using (public.es_admin() and (agencia = public.mi_ag() or public.es_global()));
drop policy if exists "invitaciones quitar" on public.invitaciones;
create policy "invitaciones quitar" on public.invitaciones for delete to authenticated using (public.es_admin() and usado is null and (agencia = public.mi_ag() or public.es_global()));

-- crea un código (solo administradores; el perfil de administrador nunca se da por código)
create or replace function public.invitar(p_rol text, p_nombre text default '', p_agencia text default '') returns text
language plpgsql security definer set search_path to 'public' as $$
declare a text := coalesce(nullif(upper(trim(p_agencia)),''), public.mi_ag()); l text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; b bytea; c text := ''; i int;
begin
  if not public.es_admin() then raise exception 'Solo el administrador puede invitar'; end if;
  if a <> public.mi_ag() and not public.es_global() then raise exception 'Solo puedes invitar a tu agencia'; end if;
  if (select count(*) from public.invitaciones where agencia = a and usado is null and vence > now()) >= 50 then raise exception 'Hay demasiados códigos sin usar; borra algunos'; end if;
  b := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid());
  i := 0;
  while length(c) < 8 loop
    if i not in (6,8,22,24) and get_byte(b,i) < 248 then c := c || substr(l, get_byte(b,i) % 31 + 1, 1); end if;
    i := i + 1;
    if i >= 32 then b := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()); i := 0; end if;
  end loop;
  insert into public.invitaciones(codigo,agencia,rol,nombre,creado_por,vence) values (c,a,p_rol,left(trim(coalesce(p_nombre,'')),60),auth.uid(),now()+interval '7 days');
  return c;
end $$;

-- uso interno: aplica el código a un usuario que aún no tiene acceso
create or replace function public.invitacion_aplicar(p_uid uuid, p_codigo text) returns boolean
language plpgsql security definer set search_path to 'public' as $$
declare v public.invitaciones;
begin
  if not exists (select 1 from public.perfiles where id = p_uid and rol = 'pendiente') then return false; end if;
  update public.invitaciones set usado = now(), usado_por = p_uid
   where codigo = regexp_replace(upper(coalesce(p_codigo,'')),'[^A-Z0-9]','','g') and usado is null and vence > now() returning * into v;
  if v.codigo is null then return false; end if;
  update public.perfiles set rol = v.rol, agencia = v.agencia where id = p_uid;
  return true;
end $$;

-- para una cuenta que ya existe y espera acceso
create or replace function public.invitacion_canjear(p_codigo text) returns boolean
language sql security definer set search_path to 'public' as $$ select auth.uid() is not null and public.invitacion_aplicar(auth.uid(), p_codigo) $$;

revoke all on function public.invitar(text,text,text) from public, anon;
revoke all on function public.invitacion_aplicar(uuid,text) from public, anon, authenticated;
revoke all on function public.invitacion_canjear(text) from public, anon;
grant execute on function public.invitar(text,text,text) to authenticated;
grant execute on function public.invitacion_canjear(text) to authenticated;

-- alta de cuentas: igual que antes; si trae código válido, entra con su perfil
create or replace function public.alta_perfil() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare v_ag text := upper(trim(coalesce(new.raw_user_meta_data->>'agencia', '')));
begin
  if not exists (select 1 from public.agencias where codigo = v_ag) then v_ag := ''; end if;
  if not exists (select 1 from public.perfiles where rol = 'admin') then
    insert into public.perfiles (id, nombre, correo, rol, agencia, global)
    values (new.id, coalesce(new.raw_user_meta_data->>'nombre', split_part(new.email,'@',1)), coalesce(new.email,''), 'admin', coalesce(nullif(v_ag,''), '23659'), true)
    on conflict (id) do nothing;
  else
    insert into public.perfiles (id, nombre, correo, rol, agencia)
    values (new.id, coalesce(new.raw_user_meta_data->>'nombre', split_part(new.email,'@',1)), coalesce(new.email,''), 'pendiente', v_ag)
    on conflict (id) do nothing;
    if coalesce(new.raw_user_meta_data->>'codigo','') <> '' then perform public.invitacion_aplicar(new.id, new.raw_user_meta_data->>'codigo'); end if;
  end if;
  return new;
end $$;
