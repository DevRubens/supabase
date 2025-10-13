drop policy if exists "upload to exports" on storage.objects;
create policy "upload to exports"
on storage.objects for insert
to authenticated
with check (bucket_id = 'exports');

drop policy if exists "update exports" on storage.objects;
create policy "update exports"
on storage.objects for update
to authenticated
using (bucket_id = 'exports')
with check (bucket_id = 'exports');
