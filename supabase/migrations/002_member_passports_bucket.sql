-- NYSC LODGE FINDER — fix the member passport storage bucket used by the Android client.
-- Safe to run after 001_initial_schema.sql; creates the private bucket if missing
-- and grants each signed-in member access only to files in their own UUID folder.

insert into storage.buckets (id, name, public)
values ('member-passports', 'member-passports', false)
on conflict (id) do update set public = false;

drop policy if exists "members upload own passport photos" on storage.objects;
create policy "members upload own passport photos"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'member-passports'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "members read own passport photos or managers" on storage.objects;
create policy "members read own passport photos or managers"
on storage.objects for select to authenticated
using (
  bucket_id = 'member-passports'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_active_manager()
  )
);

drop policy if exists "members update own passport photos" on storage.objects;
create policy "members update own passport photos"
on storage.objects for update to authenticated
using (
  bucket_id = 'member-passports'
  and (storage.foldername(name))[1] = auth.uid()::text
)
with check (
  bucket_id = 'member-passports'
  and (storage.foldername(name))[1] = auth.uid()::text
);
