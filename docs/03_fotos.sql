-- =====================================================================
-- BWM 3.0 · Pasar fotos (celular <-> computadora) · AECS
-- Bucket privado bwm-fotos. Cada usuario aprobado ve, sube y borra
-- solo lo de su carpeta (nombre de carpeta = su id). Nadie más lo ve.
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('bwm-fotos', 'bwm-fotos', false, 52428800, array['image/*','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "bwm fotos ver"    on storage.objects;
drop policy if exists "bwm fotos subir"  on storage.objects;
drop policy if exists "bwm fotos borrar" on storage.objects;

create policy "bwm fotos ver" on storage.objects for select to authenticated
  using (bucket_id = 'bwm-fotos' and (storage.foldername(name))[1] = auth.uid()::text
         and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol <> 'pendiente'));
create policy "bwm fotos subir" on storage.objects for insert to authenticated
  with check (bucket_id = 'bwm-fotos' and (storage.foldername(name))[1] = auth.uid()::text
         and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol <> 'pendiente'));
create policy "bwm fotos borrar" on storage.objects for delete to authenticated
  using (bucket_id = 'bwm-fotos' and (storage.foldername(name))[1] = auth.uid()::text);

select (select count(*) from storage.buckets where id='bwm-fotos') bucket,
       (select string_agg(policyname, ', ') from pg_policies where schemaname='storage' and tablename='objects' and policyname like 'bwm fotos%') politicas;
