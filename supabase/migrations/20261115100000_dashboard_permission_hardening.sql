alter table public.user_roles enable row level security;

revoke all on public.user_roles from public, anon, authenticated;
grant select on public.user_roles to authenticated;

drop policy if exists "Users can read their own role" on public.user_roles;
create policy "Users can read their own role"
  on public.user_roles for select
  to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Admins can manage all roles" on public.user_roles;
create policy "Admins can manage all roles"
  on public.user_roles for all
  to authenticated
  using ((select idn_private.has_admin_role()))
  with check ((select idn_private.has_admin_role()));

create or replace function public.idn_register_worker(
  requested_user_id uuid,
  requested_department_id uuid,
  requested_title text,
  requested_role public.idn_role,
  requested_status text default 'active'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can manage workers';
  end if;

  if requested_role not in ('user', 'editor', 'admin') then
    raise exception using errcode = '22023', message = 'Requested role is invalid';
  end if;

  if requested_role = 'admin' and not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can assign administrative roles';
  end if;

  if requested_status not in ('active', 'suspended', 'removed') then
    raise exception using errcode = '22023', message = 'Worker status must be active, suspended, or removed';
  end if;

  if not exists (select 1 from auth.users where id = requested_user_id) then
    raise exception using errcode = '23503', message = 'The user account does not exist';
  end if;

  if not exists (select 1 from public.idn_departments where id = requested_department_id) then
    raise exception using errcode = '23503', message = 'The department does not exist';
  end if;

  insert into public.idn_workers (user_id, department_id, title, role, status, created_by)
  values (requested_user_id, requested_department_id, requested_title, requested_role, requested_status, (select auth.uid()))
  on conflict (user_id)
  do update set department_id = excluded.department_id,
                title = excluded.title,
                role = excluded.role,
                status = excluded.status,
                updated_at = now();

  insert into public.user_roles (user_id, role)
  values (requested_user_id, requested_role)
  on conflict (user_id)
  do update set role = excluded.role;

  return jsonb_build_object('user_id', requested_user_id, 'status', requested_status, 'role', requested_role);
end;
$$;

drop policy if exists "Staff manage their own article drafts" on public.idn_news_articles;
create policy "Staff manage their own article drafts"
  on public.idn_news_articles for all
  to authenticated
  using (
    author_id = (select auth.uid())
    or (select idn_private.has_admin_role())
  )
  with check (
    (
      author_id = (select auth.uid())
      and status in ('draft', 'submitted', 'in_review', 'needs_revision', 'rejected')
    )
    or (
      (select idn_private.has_admin_role())
      and status in ('submitted', 'in_review', 'needs_revision', 'approved', 'rejected', 'published', 'unpublished')
    )
  );

grant execute on function public.idn_register_worker(uuid, uuid, text, public.idn_role, text) to authenticated;
