-- NYSC LODGE FINDER — Stage 1 database foundation
-- Apply this file in the Supabase SQL Editor for a NEW project.
-- Two user-facing interfaces only: Corps Member App + one Lodge Management Dashboard.
-- Management roles (national/state/LGA) share the same dashboard and are scoped by RLS.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  call_up_number text unique,
  full_name text,
  email text,
  phone text,
  state text,
  lga text,
  passport_path text,
  account_role text not null default 'member'
    check (account_role in ('member','manager')),
  management_level text
    check (management_level in ('national','state','lga')),
  management_state text,
  management_lga text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint manager_scope_required check (
    (account_role = 'member' and management_level is null
      and management_state is null and management_lga is null)
    or
    (account_role = 'manager' and management_level = 'national'
      and management_state is null and management_lga is null)
    or
    (account_role = 'manager' and management_level = 'state'
      and management_state is not null and management_lga is null)
    or
    (account_role = 'manager' and management_level = 'lga'
      and management_state is not null and management_lga is not null)
  )
);

create table if not exists public.lodges (
  id uuid primary key default gen_random_uuid(),
  submitted_by uuid not null references public.profiles(id) on delete restrict,
  lodge_name text not null,
  state text not null,
  lga text not null,
  town text,
  address text not null,
  monthly_rent numeric(12,2) check (monthly_rent is null or monthly_rent >= 0),
  room_capacity integer check (room_capacity is null or room_capacity >= 0),
  contact_name text,
  contact_phone text,
  whatsapp_phone text,
  facilities text[] not null default '{}',
  description text,
  photo_paths text[] not null default '{}',
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','needs_changes','suspended')),
  verification_notes text,
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists lodges_public_search_idx
  on public.lodges (state, lga, status);
create index if not exists lodges_submitted_by_idx
  on public.lodges (submitted_by, created_at desc);

create table if not exists public.lodge_reviews (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id) on delete cascade,
  reviewer_id uuid not null references public.profiles(id) on delete restrict,
  decision text not null
    check (decision in ('approved','rejected','needs_changes','suspended')),
  notes text,
  created_at timestamptz not null default now()
);

create index if not exists lodge_reviews_lodge_idx
  on public.lodge_reviews (lodge_id, created_at desc);

create table if not exists public.lodge_reports (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id) on delete cascade,
  reported_by uuid not null references public.profiles(id) on delete restrict,
  reason text not null,
  details text,
  status text not null default 'open'
    check (status in ('open','under_review','resolved','dismissed')),
  handled_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists lodge_reports_status_idx
  on public.lodge_reports (status, created_at desc);

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at before update on public.profiles
for each row execute function public.set_updated_at();
drop trigger if exists lodges_set_updated_at on public.lodges;
create trigger lodges_set_updated_at before update on public.lodges
for each row execute function public.set_updated_at();
drop trigger if exists lodge_reports_set_updated_at on public.lodge_reports;
create trigger lodge_reports_set_updated_at before update on public.lodge_reports
for each row execute function public.set_updated_at();

-- Create a basic profile automatically whenever a user registers.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, call_up_number)
  values (
    new.id,
    new.email,
    nullif(new.raw_user_meta_data ->> 'call_up_number', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

-- A member cannot promote their own account or edit management scope.
create or replace function public.protect_profile_privileges()
returns trigger language plpgsql as $$
begin
  if auth.uid() is not null and (
    new.account_role is distinct from old.account_role or
    new.management_level is distinct from old.management_level or
    new.management_state is distinct from old.management_state or
    new.management_lga is distinct from old.management_lga or
    new.is_active is distinct from old.is_active
  ) then
    raise exception 'Privileged profile fields can only be changed by a trusted administrator.';
  end if;
  return new;
end;
$$;

drop trigger if exists protect_profile_privileges on public.profiles;
create trigger protect_profile_privileges before update on public.profiles
for each row execute function public.protect_profile_privileges();

create or replace function public.is_active_manager()
returns boolean language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.account_role = 'manager'
      and p.is_active = true
  );
$$;

create or replace function public.can_manage_lodge(
  target_state text,
  target_lga text
)
returns boolean language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.account_role = 'manager'
      and p.is_active = true
      and (
        p.management_level = 'national'
        or (p.management_level = 'state'
            and lower(p.management_state) = lower(target_state))
        or (p.management_level = 'lga'
            and lower(p.management_state) = lower(target_state)
            and lower(p.management_lga) = lower(target_lga))
      )
  );
$$;

alter table public.profiles enable row level security;
alter table public.lodges enable row level security;
alter table public.lodge_reviews enable row level security;
alter table public.lodge_reports enable row level security;

drop policy if exists "profile owner or manager reads profiles" on public.profiles;
create policy "profile owner or manager reads profiles"
on public.profiles for select to authenticated
using (id = auth.uid() or public.is_active_manager());

drop policy if exists "members update own basic profile" on public.profiles;
create policy "members update own basic profile"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

drop policy if exists "public sees approved lodges" on public.lodges;
create policy "public sees approved lodges"
on public.lodges for select to anon, authenticated
using (status = 'approved');

drop policy if exists "submitter sees own lodges" on public.lodges;
create policy "submitter sees own lodges"
on public.lodges for select to authenticated
using (submitted_by = auth.uid());

drop policy if exists "scoped managers see lodges" on public.lodges;
create policy "scoped managers see lodges"
on public.lodges for select to authenticated
using (public.can_manage_lodge(state, lga));

drop policy if exists "members submit lodges" on public.lodges;
create policy "members submit lodges"
on public.lodges for insert to authenticated
with check (
  submitted_by = auth.uid()
  and status = 'pending'
  and reviewed_by is null
  and reviewed_at is null
);

drop policy if exists "managers update lodges in scope" on public.lodges;
create policy "managers update lodges in scope"
on public.lodges for update to authenticated
using (public.can_manage_lodge(state, lga))
with check (public.can_manage_lodge(state, lga));

drop policy if exists "reviewers read scoped review history" on public.lodge_reviews;
create policy "reviewers read scoped review history"
on public.lodge_reviews for select to authenticated
using (
  exists (
    select 1 from public.lodges l
    where l.id = lodge_id and public.can_manage_lodge(l.state, l.lga)
  )
);

drop policy if exists "managers create scoped review history" on public.lodge_reviews;
create policy "managers create scoped review history"
on public.lodge_reviews for insert to authenticated
with check (
  reviewer_id = auth.uid()
  and public.is_active_manager()
  and exists (
    select 1 from public.lodges l
    where l.id = lodge_id and public.can_manage_lodge(l.state, l.lga)
  )
);

drop policy if exists "members create lodge reports" on public.lodge_reports;
create policy "members create lodge reports"
on public.lodge_reports for insert to authenticated
with check (reported_by = auth.uid() and status = 'open');

drop policy if exists "reporter or scoped manager reads reports" on public.lodge_reports;
create policy "reporter or scoped manager reads reports"
on public.lodge_reports for select to authenticated
using (
  reported_by = auth.uid()
  or exists (
    select 1 from public.lodges l
    where l.id = lodge_id and public.can_manage_lodge(l.state, l.lga)
  )
);

drop policy if exists "scoped managers update reports" on public.lodge_reports;
create policy "scoped managers update reports"
on public.lodge_reports for update to authenticated
using (
  exists (
    select 1 from public.lodges l
    where l.id = lodge_id and public.can_manage_lodge(l.state, l.lga)
  )
)
with check (
  exists (
    select 1 from public.lodges l
    where l.id = lodge_id and public.can_manage_lodge(l.state, l.lga)
  )
);

-- Private file buckets. Upload paths must begin with the authenticated user's UUID.
insert into storage.buckets (id, name, public)
values ('member-photos', 'member-photos', false),
       ('lodge-photos', 'lodge-photos', false)
on conflict (id) do nothing;

drop policy if exists "users upload own member photos" on storage.objects;
create policy "users upload own member photos"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'member-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "users read own member photos or managers" on storage.objects;
create policy "users read own member photos or managers"
on storage.objects for select to authenticated
using (
  bucket_id = 'member-photos'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_active_manager()
  )
);

drop policy if exists "users upload own lodge photos" on storage.objects;
create policy "users upload own lodge photos"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'lodge-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "owners and managers read lodge photos" on storage.objects;
create policy "owners and managers read lodge photos"
on storage.objects for select to authenticated
using (
  bucket_id = 'lodge-photos'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_active_manager()
  )
);

-- NOTE: Do not expose service_role keys in the Android app or browser.
-- Create manager accounts only through a trusted server/admin process.
-- Before production, add a controlled review RPC that updates lodge status
-- and inserts lodge_reviews atomically; do not let the client write review rows directly.
