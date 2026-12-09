-- NYSC LODGE FINDER — allow a member to create their own missing profile row.
-- This is needed by the app's safe profile upsert if the auth signup trigger
-- did not create a profile row. It does not permit self-promotion to manager.

grant insert on table public.profiles to authenticated;

drop policy if exists "members create own basic profile" on public.profiles;
create policy "members create own basic profile"
on public.profiles
for insert
to authenticated
with check (
  id = auth.uid()
  and account_role = 'member'
  and management_level is null
  and management_state is null
  and management_lga is null
  and is_active = true
);

-- Keep the ordinary member read/update permissions explicit.
grant select, update on table public.profiles to authenticated;
