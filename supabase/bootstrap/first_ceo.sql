do $bootstrap_first_ceo$
declare
  target_email text := lower('REPLACE_WITH_EXACT_VERIFIED_CEO_EMAIL');
  target_user_id uuid;
  executive_department_id uuid;
begin
  if target_email = 'replace_with_exact_verified_ceo_email' then
    raise exception 'Replace the email placeholder with the verified CEO account email before running this script';
  end if;

  select u.id
  into target_user_id
  from auth.users u
  where lower(u.email) = target_email
    and u.email_confirmed_at is not null;

  if target_user_id is null then
    raise exception 'No verified Auth account matches the supplied CEO email';
  end if;

  if exists (
    select 1
    from public.user_roles
    where role = 'admin'::public.idn_role
  ) then
    raise exception 'An admin role already exists; first-CEO bootstrap is single-use';
  end if;

  select d.id
  into executive_department_id
  from public.idn_departments d
  where d.name = 'Editorial Leadership';

  if executive_department_id is null then
    raise exception 'Apply all migrations before bootstrapping the first CEO';
  end if;

  insert into public.user_roles (user_id, role)
  values (target_user_id, 'admin'::public.idn_role)
  on conflict (user_id)
  do update set role = excluded.role;

  insert into public.idn_workers (
    user_id,
    department_id,
    title,
    role,
    status,
    created_by
  )
  values (
    target_user_id,
    executive_department_id,
    'Chief Executive Officer',
    'admin'::public.idn_role,
    'active',
    target_user_id
  )
  on conflict (user_id)
  do update set department_id = excluded.department_id,
                title = excluded.title,
                role = excluded.role,
                status = 'active',
                updated_at = now();
end
$bootstrap_first_ceo$;
