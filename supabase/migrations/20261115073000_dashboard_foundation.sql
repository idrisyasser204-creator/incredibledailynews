create table if not exists public.idn_departments (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  description text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.idn_workers (
  user_id uuid primary key references auth.users (id) on delete cascade,
  department_id uuid not null references public.idn_departments (id) on delete restrict,
  title text not null,
  role public.idn_role not null default 'user',
  status text not null default 'active'
    check (status in ('active', 'suspended', 'removed')),
  created_by uuid references auth.users (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.idn_worker_tasks (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references auth.users (id) on delete restrict,
  assignee_id uuid not null references auth.users (id) on delete restrict,
  title text not null,
  description text not null,
  due_at timestamptz,
  status text not null default 'assigned'
    check (status in ('assigned', 'in_progress', 'submitted', 'completed', 'rejected')),
  submission_note text,
  submission_url text,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.idn_news_articles (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references auth.users (id) on delete cascade,
  title text not null,
  summary text not null,
  body text not null,
  category text not null default 'General',
  image_url text,
  video_url text,
  slug text not null unique,
  status text not null default 'draft'
    check (status in ('draft', 'submitted', 'in_review', 'needs_revision', 'approved', 'rejected', 'published', 'unpublished')),
  reviewer_id uuid references auth.users (id),
  review_note text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.idn_article_approvals (
  id uuid primary key default gen_random_uuid(),
  article_id uuid not null references public.idn_news_articles (id) on delete cascade,
  actor_id uuid not null references auth.users (id) on delete restrict,
  decision text not null check (decision in ('submitted', 'approved', 'rejected', 'needs_revision', 'published', 'unpublished')),
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.idn_site_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_by uuid references auth.users (id),
  updated_at timestamptz not null default now()
);

alter table public.idn_departments enable row level security;
alter table public.idn_workers enable row level security;
alter table public.idn_worker_tasks enable row level security;
alter table public.idn_news_articles enable row level security;
alter table public.idn_article_approvals enable row level security;
alter table public.idn_site_settings enable row level security;

create or replace function idn_private.has_admin_role()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_roles
    where user_id = (select auth.uid())
      and role = 'admin'::public.idn_role
  );
$$;

create or replace function idn_private.has_editor_role()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_roles
    where user_id = (select auth.uid())
      and role in ('editor'::public.idn_role, 'admin'::public.idn_role)
  );
$$;

revoke all on function idn_private.has_admin_role() from public, anon, authenticated;
revoke all on function idn_private.has_editor_role() from public, anon, authenticated;
grant execute on function idn_private.has_admin_role() to authenticated;
grant execute on function idn_private.has_editor_role() to authenticated;

revoke all on public.idn_departments from public, anon, authenticated;
revoke all on public.idn_workers from public, anon, authenticated;
revoke all on public.idn_worker_tasks from public, anon, authenticated;
revoke all on public.idn_news_articles from public, anon, authenticated;
revoke all on public.idn_article_approvals from public, anon, authenticated;
revoke all on public.idn_site_settings from public, anon, authenticated;

grant select on public.idn_departments to anon, authenticated;
grant select on public.idn_news_articles to anon, authenticated;
grant select on public.idn_site_settings to anon, authenticated;

grant select, insert, update, delete on public.idn_workers to authenticated;
grant select, insert, update, delete on public.idn_worker_tasks to authenticated;
grant select, insert, update, delete on public.idn_news_articles to authenticated;
grant select, insert, update on public.idn_article_approvals to authenticated;

drop policy if exists "Public view published articles" on public.idn_news_articles;
create policy "Public view published articles" on public.idn_news_articles
  for select to anon, authenticated using (status = 'published');

drop policy if exists "Staff manage their own article drafts" on public.idn_news_articles;
create policy "Staff manage their own article drafts" on public.idn_news_articles
  for all to authenticated
  using (
    author_id = (select auth.uid())
    or (select idn_private.has_admin_role())
    or (select idn_private.has_editor_role())
  )
  with check (
    (
      author_id = (select auth.uid())
      or (select idn_private.has_admin_role())
      or (select idn_private.has_editor_role())
    )
    and (
      status in ('draft', 'submitted', 'in_review', 'needs_revision', 'approved', 'rejected', 'published', 'unpublished')
    )
  );

drop policy if exists "Readers can view public article metadata" on public.idn_news_articles;
create policy "Readers can view public article metadata" on public.idn_news_articles
  for select to anon, authenticated using (status = 'published' or author_id = (select auth.uid()));

drop policy if exists "Department registry is readable" on public.idn_departments;
create policy "Department registry is readable" on public.idn_departments
  for select to anon, authenticated using (true);

drop policy if exists "CEO manages workers" on public.idn_workers;
create policy "CEO manages workers" on public.idn_workers
  for all to authenticated
  using ((select idn_private.has_admin_role()))
  with check ((select idn_private.has_admin_role()));

drop policy if exists "Workers can view own details" on public.idn_workers;
create policy "Workers can view own details" on public.idn_workers
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Admin manages tasks" on public.idn_worker_tasks;
create policy "Admin manages tasks" on public.idn_worker_tasks
  for all to authenticated
  using (
    assignee_id = (select auth.uid())
    or created_by = (select auth.uid())
    or (select idn_private.has_admin_role())
  )
  with check (
    assignee_id = (select auth.uid())
    or created_by = (select auth.uid())
    or (select idn_private.has_admin_role())
  );

drop policy if exists "Site settings admin only" on public.idn_site_settings;
create policy "Site settings admin only" on public.idn_site_settings
  for all to authenticated
  using ((select idn_private.has_admin_role()))
  with check ((select idn_private.has_admin_role()));

drop policy if exists "Approval log visible to authors and admins" on public.idn_article_approvals;
create policy "Approval log visible to authors and admins" on public.idn_article_approvals
  for select to authenticated
  using (
    exists (
      select 1 from public.idn_news_articles a
      where a.id = article_id
        and (a.author_id = (select auth.uid()) or (select idn_private.has_admin_role()))
    )
  );

drop policy if exists "Admins can add approval logs" on public.idn_article_approvals;
create policy "Admins can add approval logs" on public.idn_article_approvals
  for insert to authenticated
  with check ((select idn_private.has_admin_role()));

create or replace function idn_private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger idn_departments_updated_at
  before update on public.idn_departments
  for each row execute function idn_private.set_updated_at();

create trigger idn_workers_updated_at
  before update on public.idn_workers
  for each row execute function idn_private.set_updated_at();

create trigger idn_worker_tasks_updated_at
  before update on public.idn_worker_tasks
  for each row execute function idn_private.set_updated_at();

create trigger idn_articles_updated_at
  before update on public.idn_news_articles
  for each row execute function idn_private.set_updated_at();

create trigger idn_site_settings_updated_at
  before update on public.idn_site_settings
  for each row execute function idn_private.set_updated_at();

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

create or replace function public.idn_update_worker_status(requested_user_id uuid, requested_status text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can manage worker status';
  end if;

  if requested_status not in ('active', 'suspended', 'removed') then
    raise exception using errcode = '22023', message = 'Status is invalid';
  end if;

  update public.idn_workers
  set status = requested_status,
      updated_at = now()
  where user_id = requested_user_id;

  if not found then
    raise exception using errcode = '22023', message = 'The worker record does not exist';
  end if;

  return jsonb_build_object('user_id', requested_user_id, 'status', requested_status);
end;
$$;

create or replace function public.idn_assign_task(
  requested_assignee_id uuid,
  requested_title text,
  requested_description text,
  requested_due_at timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
  declare
    task_id uuid;
  begin
    if not (select idn_private.has_admin_role()) then
      raise exception using errcode = '42501', message = 'Only CEO/admin accounts can assign tasks';
    end if;

    insert into public.idn_worker_tasks (created_by, assignee_id, title, description, due_at)
    values ((select auth.uid()), requested_assignee_id, requested_title, requested_description, requested_due_at)
    returning id into task_id;

    return jsonb_build_object('task_id', task_id, 'status', 'assigned');
  end;
$$;

create or replace function public.idn_submit_task(
  requested_task_id uuid,
  requested_note text,
  requested_url text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.idn_worker_tasks
    where id = requested_task_id
      and assignee_id = (select auth.uid())
  ) then
    raise exception using errcode = '42501', message = 'Only the assignee can submit a task';
  end if;

  update public.idn_worker_tasks
  set status = 'submitted',
      submission_note = requested_note,
      submission_url = requested_url,
      updated_at = now()
  where id = requested_task_id;

  return jsonb_build_object('task_id', requested_task_id, 'status', 'submitted');
end;
$$;

create or replace function public.idn_update_task_status(
  requested_task_id uuid,
  requested_status text,
  requested_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can manage task status';
  end if;

  if requested_status not in ('assigned', 'in_progress', 'submitted', 'completed', 'rejected') then
    raise exception using errcode = '22023', message = 'Task status is invalid';
  end if;

  update public.idn_worker_tasks
  set status = requested_status,
      submission_note = coalesce(requested_note, submission_note),
      completed_at = case when requested_status = 'completed' then now() else completed_at end,
      updated_at = now()
  where id = requested_task_id;

  if not found then
    raise exception using errcode = '22023', message = 'Task does not exist';
  end if;

  return jsonb_build_object('task_id', requested_task_id, 'status', requested_status);
end;
$$;

create or replace function public.idn_create_article(
  requested_title text,
  requested_summary text,
  requested_body text,
  requested_category text,
  requested_image_url text default null,
  requested_video_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  article_id uuid;
  slug_value text;
begin
  if not (select idn_private.has_editor_role()) then
    raise exception using errcode = '42501', message = 'Only authorised staff can create articles';
  end if;

  slug_value := lower(regexp_replace(trim(requested_title), '[^a-z0-9]+', '-', 'g'));
  slug_value := regexp_replace(slug_value, '^-|-$', '', 'g');
  if slug_value = '' then
    slug_value := 'story';
  end if;

  insert into public.idn_news_articles (
    author_id,
    title,
    summary,
    body,
    category,
    image_url,
    video_url,
    slug,
    status
  )
  values (
    (select auth.uid()),
    requested_title,
    requested_summary,
    requested_body,
    requested_category,
    requested_image_url,
    requested_video_url,
    slug_value || '-' || to_char(now(), 'YYYYMMDDHH24MISS'),
    'draft'
  )
  returning id into article_id;

  return jsonb_build_object('article_id', article_id, 'status', 'draft');
end;
$$;

create or replace function public.idn_submit_article_for_review(requested_article_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.idn_news_articles
    where id = requested_article_id
      and author_id = (select auth.uid())
  ) and not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only the author or an admin may submit an article';
  end if;

  update public.idn_news_articles
  set status = 'submitted',
      updated_at = now()
  where id = requested_article_id;

  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'submitted', 'Submitted for approval');

  return jsonb_build_object('article_id', requested_article_id, 'status', 'submitted');
end;
$$;

create or replace function public.idn_approve_article(requested_article_id uuid, requested_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  article_row public.idn_news_articles%rowtype;
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can approve publication';
  end if;

  select * into article_row
  from public.idn_news_articles
  where id = requested_article_id;

  if not found then
    raise exception using errcode = '22023', message = 'Article does not exist';
  end if;

  if article_row.author_id = (select auth.uid()) then
    raise exception using errcode = '42501', message = 'Workers cannot approve their own articles';
  end if;

  update public.idn_news_articles
  set status = 'approved',
      reviewer_id = (select auth.uid()),
      review_note = requested_note,
      updated_at = now()
  where id = requested_article_id;

  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'approved', coalesce(requested_note, 'Approved by CEO'));

  return jsonb_build_object('article_id', requested_article_id, 'status', 'approved');
end;
$$;

create or replace function public.idn_reject_article(requested_article_id uuid, requested_note text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can reject articles';
  end if;

  update public.idn_news_articles
  set status = 'rejected',
      reviewer_id = (select auth.uid()),
      review_note = requested_note,
      updated_at = now()
  where id = requested_article_id;

  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'rejected', requested_note);

  return jsonb_build_object('article_id', requested_article_id, 'status', 'rejected');
end;
$$;

create or replace function public.idn_request_article_correction(requested_article_id uuid, requested_note text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can request corrections';
  end if;

  update public.idn_news_articles
  set status = 'needs_revision',
      reviewer_id = (select auth.uid()),
      review_note = requested_note,
      updated_at = now()
  where id = requested_article_id;

  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'needs_revision', requested_note);

  return jsonb_build_object('article_id', requested_article_id, 'status', 'needs_revision');
end;
$$;

create or replace function public.idn_publish_article(requested_article_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can publish articles';
  end if;

  update public.idn_news_articles
  set status = 'published',
      published_at = now(),
      review_note = coalesce(review_note, 'Published by CEO'),
      updated_at = now()
  where id = requested_article_id
    and status = 'approved';

  if not found then
    raise exception using errcode = '22023', message = 'Approval is required before publication';
  end if;

  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'published', 'Published to public newsroom');

  return jsonb_build_object('article_id', requested_article_id, 'status', 'published');
end;
$$;

create or replace function public.idn_unpublish_article(requested_article_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only CEO/admin accounts can unpublish articles';
  end if;

  update public.idn_news_articles
  set status = 'unpublished',
      published_at = null,
      updated_at = now()
  where id = requested_article_id;

  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'unpublished', 'Article removed from public newsroom');

  return jsonb_build_object('article_id', requested_article_id, 'status', 'unpublished');
end;
$$;

create or replace function public.idn_get_pending_articles()
returns table (
  id uuid,
  title text,
  summary text,
  category text,
  status text,
  author_id uuid,
  author_name text,
  created_at timestamptz,
  review_note text
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) and not (select idn_private.has_editor_role()) then
    raise exception using errcode = '42501', message = 'Staff access is required';
  end if;

  return query
  select a.id,
         a.title,
         a.summary,
         a.category,
         a.status,
         a.author_id,
         p.full_name,
         a.created_at,
         a.review_note
  from public.idn_news_articles a
  left join public.profiles p on p.id = a.author_id
  where a.status in ('submitted', 'in_review', 'needs_revision', 'approved', 'rejected')
  order by a.created_at desc;
end;
$$;

create or replace function public.idn_get_worker_directory()
returns table (
  user_id uuid,
  full_name text,
  department_name text,
  title text,
  role public.idn_role,
  status text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role()) and not (select idn_private.has_editor_role()) then
    raise exception using errcode = '42501', message = 'Staff access is required';
  end if;

  return query
  select w.user_id,
         p.full_name,
         d.name,
         w.title,
         w.role,
         w.status,
         w.created_at
  from public.idn_workers w
  join public.profiles p on p.id = w.user_id
  join public.idn_departments d on d.id = w.department_id
  order by w.created_at desc;
end;
$$;

revoke all on function public.idn_register_worker(uuid, uuid, text, public.idn_role, text) from public, anon;
revoke all on function public.idn_update_worker_status(uuid, text) from public, anon;
revoke all on function public.idn_assign_task(uuid, text, text, timestamptz) from public, anon;
revoke all on function public.idn_submit_task(uuid, text, text) from public, anon;
revoke all on function public.idn_update_task_status(uuid, text, text) from public, anon;
revoke all on function public.idn_create_article(text, text, text, text, text, text) from public, anon;
revoke all on function public.idn_submit_article_for_review(uuid) from public, anon;
revoke all on function public.idn_approve_article(uuid, text) from public, anon;
revoke all on function public.idn_reject_article(uuid, text) from public, anon;
revoke all on function public.idn_request_article_correction(uuid, text) from public, anon;
revoke all on function public.idn_publish_article(uuid) from public, anon;
revoke all on function public.idn_unpublish_article(uuid) from public, anon;
revoke all on function public.idn_get_pending_articles() from public, anon;
revoke all on function public.idn_get_worker_directory() from public, anon;

grant execute on function public.idn_register_worker(uuid, uuid, text, public.idn_role, text) to authenticated;
grant execute on function public.idn_update_worker_status(uuid, text) to authenticated;
grant execute on function public.idn_assign_task(uuid, text, text, timestamptz) to authenticated;
grant execute on function public.idn_submit_task(uuid, text, text) to authenticated;
grant execute on function public.idn_update_task_status(uuid, text, text) to authenticated;
grant execute on function public.idn_create_article(text, text, text, text, text, text) to authenticated;
grant execute on function public.idn_submit_article_for_review(uuid) to authenticated;
grant execute on function public.idn_approve_article(uuid, text) to authenticated;
grant execute on function public.idn_reject_article(uuid, text) to authenticated;
grant execute on function public.idn_request_article_correction(uuid, text) to authenticated;
grant execute on function public.idn_publish_article(uuid) to authenticated;
grant execute on function public.idn_unpublish_article(uuid) to authenticated;
grant execute on function public.idn_get_pending_articles() to authenticated;
grant execute on function public.idn_get_worker_directory() to authenticated;

insert into public.idn_departments (name, description) values
  ('Media & News', 'Reporting and article production team'),
  ('IDN TV', 'Video storytelling and production'),
  ('IDN Radio', 'Audio news, programs, and radio operations'),
  ('Education', 'Courses, lessons, assessments, and student support'),
  ('Marketplace', 'Seller verification, listings, orders, and commerce operations'),
  ('Communications', 'Press, public relations, enquiries, and organizational communication'),
  ('Social Media', 'Social content planning, scheduling, and community management'),
  ('Digital Services', 'Customer digital products and service delivery'),
  ('Website Development', 'Website engineering, testing, and technical operations'),
  ('Digital Operations', 'Internal systems, security, and operational administration'),
  ('Editorial Leadership', 'Executive review and publication approval')
on conflict (name) do nothing;
