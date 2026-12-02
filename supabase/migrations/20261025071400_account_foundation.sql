create schema if not exists idn_private;
revoke all on schema idn_private from public;
grant usage on schema idn_private to authenticated;

do $$
begin
  create type public.idn_role as enum ('user', 'editor', 'admin');
exception
  when duplicate_object then null;
end
$$;

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null check (username ~ '^[a-z0-9_]{3,24}$'),
  full_name text not null check (char_length(full_name) between 1 and 100),
  account_type text not null default 'reader' check (account_type in ('reader', 'student')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists profiles_username_lower_unique
  on public.profiles (lower(username));

create table if not exists public.user_roles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  role public.idn_role not null default 'user',
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;

revoke all on public.profiles from public, anon, authenticated;
grant select on public.profiles to authenticated;
grant update (username, full_name, account_type) on public.profiles to authenticated;
revoke all on public.user_roles from public, anon, authenticated;

create or replace function idn_private.is_verified_user()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from auth.users
    where id = (select auth.uid())
      and email_confirmed_at is not null
  );
$$;

revoke all on function idn_private.is_verified_user() from public;
grant execute on function idn_private.is_verified_user() to authenticated;

drop policy if exists "Verified users read their profile" on public.profiles;
create policy "Verified users read their profile"
  on public.profiles for select
  to authenticated
  using (id = (select auth.uid()) and (select idn_private.is_verified_user()));

drop policy if exists "Verified users update their profile" on public.profiles;
create policy "Verified users update their profile"
  on public.profiles for update
  to authenticated
  using (id = (select auth.uid()) and (select idn_private.is_verified_user()))
  with check (id = (select auth.uid()) and (select idn_private.is_verified_user()));

create or replace function idn_private.set_profile_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke all on function idn_private.set_profile_updated_at() from public;
grant execute on function idn_private.set_profile_updated_at() to authenticated;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function idn_private.set_profile_updated_at();

create or replace function idn_private.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  requested_username text := lower(trim(coalesce(new.raw_user_meta_data ->> 'username', '')));
  requested_name text := trim(coalesce(new.raw_user_meta_data ->> 'full_name', ''));
  requested_type text := coalesce(new.raw_user_meta_data ->> 'account_type', 'reader');
begin
  if requested_username !~ '^[a-z0-9_]{3,24}$' then
    raise exception 'Username must contain 3–24 letters, numbers, or underscores';
  end if;

  if char_length(requested_name) not between 1 and 100 then
    raise exception 'Full name must contain 1–100 characters';
  end if;

  if requested_type not in ('reader', 'student') then
    requested_type := 'reader';
  end if;

  insert into public.profiles (id, username, full_name, account_type)
  values (new.id, requested_username, requested_name, requested_type);

  insert into public.user_roles (user_id, role)
  values (new.id, 'user');

  return new;
end;
$$;

revoke all on function idn_private.handle_new_auth_user() from public;
grant usage on schema idn_private to supabase_auth_admin;
grant execute on function idn_private.handle_new_auth_user() to supabase_auth_admin;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function idn_private.handle_new_auth_user();
