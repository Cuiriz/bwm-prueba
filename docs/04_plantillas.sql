-- =====================================================================
-- BWM 3.0 · Plantillas y formatos para todas las agencias · AECS
-- Bucket privado bwm-plantillas: lo descarga cualquier usuario aprobado
-- (de cualquier agencia); solo el administrador global sube/reemplaza/quita.
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit)
values ('bwm-plantillas', 'bwm-plantillas', false, 52428800)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;

drop policy if exists "bwm plantillas ver"     on storage.objects;
drop policy if exists "bwm plantillas subir"   on storage.objects;
drop policy if exists "bwm plantillas cambiar" on storage.objects;
drop policy if exists "bwm plantillas quitar"  on storage.objects;

create policy "bwm plantillas ver" on storage.objects for select to authenticated
  using (bucket_id = 'bwm-plantillas' and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol <> 'pendiente'));
create policy "bwm plantillas subir" on storage.objects for insert to authenticated
  with check (bucket_id = 'bwm-plantillas' and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol = 'admin' and p.global));
create policy "bwm plantillas cambiar" on storage.objects for update to authenticated
  using (bucket_id = 'bwm-plantillas' and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol = 'admin' and p.global))
  with check (bucket_id = 'bwm-plantillas' and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol = 'admin' and p.global));
create policy "bwm plantillas quitar" on storage.objects for delete to authenticated
  using (bucket_id = 'bwm-plantillas' and exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol = 'admin' and p.global));

select (select count(*) from storage.buckets where id='bwm-plantillas') bucket,
       (select string_agg(policyname, ', ') from pg_policies where schemaname='storage' and tablename='objects' and policyname like 'bwm plantillas%') politicas;
