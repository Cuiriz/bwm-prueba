-- BWM 3.0 · 08 · Perfil Seguridad (vigilancia) · v1.0 · © AECS
-- Solo lee y contesta avisos (SOS) y los teléfonos de ayuda. No ve tickets, rutas, incidencias, chat ni importes.
-- Requiere 01 a 07. Se puede correr más de una vez. No toca documentos.
alter table public.perfiles drop constraint if exists perfiles_rol_check;
alter table public.perfiles add constraint perfiles_rol_check check (rol in ('admin','control','ayudante','captura','consulta','vendedor','supervisor','sanidad','gerente','vigilancia','pendiente'));
alter table public.invitaciones drop constraint if exists invitaciones_rol_check;
alter table public.invitaciones add constraint invitaciones_rol_check check (rol in ('control','ayudante','captura','consulta','vendedor','supervisor','sanidad','gerente','vigilancia') and (rol <> 'vendedor' or ruta ~ '^[A-Za-z0-9]{1,12}$'));

create or replace function public.puede_leer_doc(p_path text) returns boolean language sql stable security definer set search_path to 'public' as
$$ select case public.mi_rol()
     when 'vendedor' then public.doc_de_mi_ruta(p_path) or p_path ~ '^avisos/[^~]*~[0-9]+_TODOS_'
     when 'vigilancia' then split_part(p_path,'/',1) = 'avisos' or p_path ~ '^config/[^~]*~ajustes$'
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
     when 'vigilancia' then split_part(p_path,'/',1) = 'avisos'
     when 'vendedor' then split_part(p_path,'/',1) = 'avisos' and public.doc_de_mi_ruta(p_path)
     else public.puede_escribir() and split_part(p_path,'/',1) not in ('mapa','config') end $$;

drop policy if exists "bwm plantillas ver" on storage.objects;
create policy "bwm plantillas ver" on storage.objects for select to authenticated
  using (bucket_id = 'bwm-plantillas' and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol not in ('pendiente','vendedor','vigilancia')));
notify pgrst, 'reload schema';
