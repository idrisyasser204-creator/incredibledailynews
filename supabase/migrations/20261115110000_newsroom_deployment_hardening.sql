create or replace function idn_private.has_admin_role()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_roles r
    join auth.users u on u.id = r.user_id
    where r.user_id = (select auth.uid())
      and r.role = 'admin'::public.idn_role
      and u.email_confirmed_at is not null
      and not exists (
        select 1
        from public.idn_workers w
        where w.user_id = r.user_id
          and w.status <> 'active'
      )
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
    from public.user_roles r
    join auth.users u on u.id = r.user_id
    where r.user_id = (select auth.uid())
      and r.role in ('editor'::public.idn_role, 'admin'::public.idn_role)
      and u.email_confirmed_at is not null
      and not exists (
        select 1
        from public.idn_workers w
        where w.user_id = r.user_id
          and w.status <> 'active'
      )
  );
$$;

grant execute on function idn_private.has_admin_role() to authenticated;
grant execute on function idn_private.has_editor_role() to authenticated;

update public.user_roles r
set role = 'user'::public.idn_role
where r.role in ('editor'::public.idn_role, 'admin'::public.idn_role)
  and exists (
    select 1
    from public.idn_workers w
    where w.user_id = r.user_id
      and w.status <> 'active'
  );

drop policy if exists "CEO manages workers" on public.idn_workers;
drop policy if exists "Workers can view own details" on public.idn_workers;
create policy "Workers and CEO read worker details"
  on public.idn_workers for select
  to authenticated
  using (user_id = (select auth.uid()) or (select idn_private.has_admin_role()));
revoke insert, update, delete on public.idn_workers from public, anon, authenticated;
grant select on public.idn_workers to authenticated;

drop policy if exists "Admin manages tasks" on public.idn_worker_tasks;
create policy "Assignees and CEO read tasks"
  on public.idn_worker_tasks for select
  to authenticated
  using (
    (
      assignee_id = (select auth.uid())
      and exists (
        select 1
        from public.idn_workers w
        where w.user_id = (select auth.uid())
          and w.status = 'active'
      )
    )
    or (select idn_private.has_admin_role())
  );
revoke insert, update, delete on public.idn_worker_tasks from public, anon, authenticated;
grant select on public.idn_worker_tasks to authenticated;

drop policy if exists "Public view published articles" on public.idn_news_articles;
drop policy if exists "Staff manage their own article drafts" on public.idn_news_articles;
drop policy if exists "Readers can view public article metadata" on public.idn_news_articles;
create policy "Public read published articles"
  on public.idn_news_articles for select
  to anon, authenticated
  using (status = 'published');
create policy "Authors and CEO read private articles"
  on public.idn_news_articles for select
  to authenticated
  using (
    author_id = (select auth.uid())
    or (select idn_private.has_admin_role())
  );
revoke insert, update, delete on public.idn_news_articles from public, anon, authenticated;
grant select on public.idn_news_articles to anon, authenticated;

drop policy if exists "Admins can add approval logs" on public.idn_article_approvals;
revoke insert, update, delete on public.idn_article_approvals from public, anon, authenticated;
grant select on public.idn_article_approvals to authenticated;

drop policy if exists "Approval log visible to authors and admins" on public.idn_article_approvals;
create policy "Authors and CEO read approval history"
  on public.idn_article_approvals for select
  to authenticated
  using (
    (select idn_private.has_admin_role())
    or exists (
      select 1
      from public.idn_news_articles a
      where a.id = article_id
        and a.author_id = (select auth.uid())
    )
  );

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
declare
  other_active_admins integer;
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can manage workers';
  end if;
  if requested_role not in ('user', 'editor', 'admin') then
    raise exception using errcode = '22023', message = 'Requested role is invalid';
  end if;
  if requested_status not in ('active', 'suspended', 'removed') then
    raise exception using errcode = '22023', message = 'Worker status must be active, suspended, or removed';
  end if;
  if nullif(trim(requested_title), '') is null then
    raise exception using errcode = '22023', message = 'A worker title is required';
  end if;
  if not exists (
    select 1 from auth.users
    where id = requested_user_id and email_confirmed_at is not null
  ) then
    raise exception using errcode = '23503', message = 'The verified user account does not exist';
  end if;
  if not exists (
    select 1 from public.idn_departments where id = requested_department_id
  ) then
    raise exception using errcode = '23503', message = 'The department does not exist';
  end if;
  if (requested_status <> 'active' or requested_role <> 'admin')
    and exists (
      select 1 from public.user_roles
      where user_id = requested_user_id and role = 'admin'::public.idn_role
    ) then
    select count(*) into other_active_admins
    from public.user_roles r
    join auth.users u on u.id = r.user_id and u.email_confirmed_at is not null
    where r.role = 'admin'::public.idn_role
      and r.user_id <> requested_user_id
      and not exists (
        select 1 from public.idn_workers w
        where w.user_id = r.user_id and w.status <> 'active'
      );
    if other_active_admins = 0 then
      raise exception using errcode = '23514', message = 'At least one other active CEO/admin must remain';
    end if;
  end if;

  insert into public.idn_workers (user_id, department_id, title, role, status, created_by)
  values (requested_user_id, requested_department_id, trim(requested_title), requested_role, requested_status, (select auth.uid()))
  on conflict (user_id)
  do update set department_id = excluded.department_id,
                title = excluded.title,
                role = excluded.role,
                status = excluded.status,
                updated_at = now();

  insert into public.user_roles (user_id, role)
  values (
    requested_user_id,
    case when requested_status = 'active' then requested_role else 'user'::public.idn_role end
  )
  on conflict (user_id)
  do update set role = excluded.role;

  return jsonb_build_object(
    'user_id', requested_user_id,
    'status', requested_status,
    'role', requested_role
  );
end;
$$;

create or replace function public.idn_update_worker_status(
  requested_user_id uuid,
  requested_status text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  worker_role public.idn_role;
  other_active_admins integer;
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can manage worker status';
  end if;
  if requested_status not in ('active', 'suspended', 'removed') then
    raise exception using errcode = '22023', message = 'Status is invalid';
  end if;

  select role into worker_role
  from public.idn_workers
  where user_id = requested_user_id
  for update;
  if not found then
    raise exception using errcode = '22023', message = 'The worker record does not exist';
  end if;

  if requested_status <> 'active' and worker_role = 'admin' then
    select count(*) into other_active_admins
    from public.user_roles r
    join auth.users u on u.id = r.user_id and u.email_confirmed_at is not null
    where r.role = 'admin'::public.idn_role
      and r.user_id <> requested_user_id
      and not exists (
        select 1 from public.idn_workers w
        where w.user_id = r.user_id and w.status <> 'active'
      );
    if other_active_admins = 0 then
      raise exception using errcode = '23514', message = 'At least one other active CEO/admin must remain';
    end if;
  end if;

  update public.idn_workers
  set status = requested_status,
      updated_at = now()
  where user_id = requested_user_id;

  update public.user_roles
  set role = case when requested_status = 'active' then worker_role else 'user'::public.idn_role end
  where user_id = requested_user_id;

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
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can assign tasks';
  end if;
  if nullif(trim(requested_title), '') is null or nullif(trim(requested_description), '') is null then
    raise exception using errcode = '22023', message = 'Task title and details are required';
  end if;
  if not exists (
    select 1 from public.idn_workers
    where user_id = requested_assignee_id and status = 'active'
  ) then
    raise exception using errcode = '22023', message = 'Tasks can only be assigned to active workers';
  end if;

  insert into public.idn_worker_tasks (created_by, assignee_id, title, description, due_at)
  values ((select auth.uid()), requested_assignee_id, trim(requested_title), trim(requested_description), requested_due_at)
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
    select 1 from public.idn_worker_tasks t
    join public.idn_workers w on w.user_id = t.assignee_id and w.status = 'active'
    where t.id = requested_task_id
      and t.assignee_id = (select auth.uid())
      and t.status in ('assigned', 'in_progress', 'rejected')
  ) then
    raise exception using errcode = '42501', message = 'Only the assigned active worker can submit an open task';
  end if;
  if nullif(trim(requested_note), '') is null then
    raise exception using errcode = '22023', message = 'A completion note is required';
  end if;
  if requested_url is not null and requested_url !~* '^https://' then
    raise exception using errcode = '22023', message = 'Submission links must use HTTPS';
  end if;

  update public.idn_worker_tasks
  set status = 'submitted',
      submission_note = trim(requested_note),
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
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can review tasks';
  end if;
  if requested_status not in ('completed', 'rejected') then
    raise exception using errcode = '22023', message = 'CEO task decisions must be completed or rejected';
  end if;
  if requested_status = 'rejected' and nullif(trim(requested_note), '') is null then
    raise exception using errcode = '22023', message = 'A reason is required when rejecting a task';
  end if;

  update public.idn_worker_tasks
  set status = requested_status,
      submission_note = case when requested_note is null then submission_note else trim(requested_note) end,
      completed_at = case when requested_status = 'completed' then now() else null end,
      updated_at = now()
  where id = requested_task_id
    and status = 'submitted';
  if not found then
    raise exception using errcode = '22023', message = 'Only submitted tasks can be reviewed';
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
    raise exception using errcode = '42501', message = 'Only active editorial staff can create articles';
  end if;
  if nullif(trim(requested_title), '') is null
    or nullif(trim(requested_summary), '') is null
    or nullif(trim(requested_body), '') is null
    or nullif(trim(requested_category), '') is null then
    raise exception using errcode = '22023', message = 'Title, summary, category, and article body are required';
  end if;
  if (requested_image_url is not null and requested_image_url !~* '^(https://|http://(localhost|127[.]0[.]0[.]1)(:[0-9]+)?/)')
    or (requested_video_url is not null and requested_video_url !~* '^(https://|http://(localhost|127[.]0[.]0[.]1)(:[0-9]+)?/)') then
    raise exception using errcode = '22023', message = 'Media links must use HTTPS';
  end if;

  slug_value := lower(regexp_replace(trim(requested_title), '[^a-z0-9]+', '-', 'g'));
  slug_value := regexp_replace(slug_value, '^-|-$', '', 'g');
  if slug_value = '' then
    slug_value := 'story';
  end if;

  insert into public.idn_news_articles (
    author_id, title, summary, body, category, image_url, video_url, slug, status
  )
  values (
    (select auth.uid()), trim(requested_title), trim(requested_summary), trim(requested_body),
    trim(requested_category), requested_image_url, requested_video_url,
    slug_value || '-' || gen_random_uuid()::text, 'draft'
  )
  returning id into article_id;
  return jsonb_build_object('article_id', article_id, 'status', 'draft');
end;
$$;

create or replace function public.idn_update_article_draft(
  requested_article_id uuid,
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
begin
  if not (select idn_private.has_editor_role()) then
    raise exception using errcode = '42501', message = 'Only active editorial staff can edit articles';
  end if;
  if nullif(trim(requested_title), '') is null
    or nullif(trim(requested_summary), '') is null
    or nullif(trim(requested_body), '') is null
    or nullif(trim(requested_category), '') is null then
    raise exception using errcode = '22023', message = 'Title, summary, category, and article body are required';
  end if;
  if (requested_image_url is not null and requested_image_url !~* '^(https://|http://(localhost|127[.]0[.]0[.]1)(:[0-9]+)?/)')
    or (requested_video_url is not null and requested_video_url !~* '^(https://|http://(localhost|127[.]0[.]0[.]1)(:[0-9]+)?/)') then
    raise exception using errcode = '22023', message = 'Media links must use HTTPS';
  end if;

  update public.idn_news_articles
  set title = trim(requested_title),
      summary = trim(requested_summary),
      body = trim(requested_body),
      category = trim(requested_category),
      image_url = requested_image_url,
      video_url = requested_video_url,
      updated_at = now()
  where id = requested_article_id
    and author_id = (select auth.uid())
    and status in ('draft', 'needs_revision', 'rejected');
  if not found then
    raise exception using errcode = '42501', message = 'Only your draft or returned article can be edited';
  end if;
  return jsonb_build_object('article_id', requested_article_id, 'status', 'draft');
end;
$$;

create or replace function public.idn_submit_article_for_review(requested_article_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_editor_role()) then
    raise exception using errcode = '42501', message = 'Only active editorial staff can submit articles';
  end if;
  update public.idn_news_articles
  set status = 'submitted',
      updated_at = now()
  where id = requested_article_id
    and author_id = (select auth.uid())
    and status in ('draft', 'needs_revision', 'rejected');
  if not found then
    raise exception using errcode = '42501', message = 'Only your draft or returned article can be submitted';
  end if;
  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'submitted', 'Submitted for approval');
  return jsonb_build_object('article_id', requested_article_id, 'status', 'submitted');
end;
$$;

create or replace function public.idn_approve_article(
  requested_article_id uuid,
  requested_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  article_row public.idn_news_articles%rowtype;
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can approve articles';
  end if;
  select * into article_row
  from public.idn_news_articles
  where id = requested_article_id
  for update;
  if not found then
    raise exception using errcode = '22023', message = 'Article does not exist';
  end if;
  if article_row.author_id = (select auth.uid()) then
    raise exception using errcode = '42501', message = 'You cannot approve your own article';
  end if;
  if article_row.status not in ('submitted', 'in_review') then
    raise exception using errcode = '22023', message = 'Only submitted articles can be approved';
  end if;

  update public.idn_news_articles
  set status = 'approved',
      reviewer_id = (select auth.uid()),
      review_note = nullif(trim(requested_note), ''),
      updated_at = now()
  where id = requested_article_id;
  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'approved', nullif(trim(requested_note), ''));
  return jsonb_build_object('article_id', requested_article_id, 'status', 'approved');
end;
$$;

create or replace function public.idn_reject_article(
  requested_article_id uuid,
  requested_note text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  article_author uuid;
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can reject articles';
  end if;
  if nullif(trim(requested_note), '') is null then
    raise exception using errcode = '22023', message = 'A rejection explanation is required';
  end if;
  select author_id into article_author
  from public.idn_news_articles
  where id = requested_article_id
    and status in ('submitted', 'in_review');
  if not found then
    raise exception using errcode = '22023', message = 'Only submitted articles can be rejected';
  end if;
  if article_author = (select auth.uid()) then
    raise exception using errcode = '42501', message = 'You cannot reject your own article';
  end if;
  update public.idn_news_articles
  set status = 'rejected',
      reviewer_id = (select auth.uid()),
      review_note = trim(requested_note),
      updated_at = now()
  where id = requested_article_id;
  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'rejected', trim(requested_note));
  return jsonb_build_object('article_id', requested_article_id, 'status', 'rejected');
end;
$$;

create or replace function public.idn_request_article_correction(
  requested_article_id uuid,
  requested_note text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  article_author uuid;
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can request corrections';
  end if;
  if nullif(trim(requested_note), '') is null then
    raise exception using errcode = '22023', message = 'Correction instructions are required';
  end if;
  select author_id into article_author
  from public.idn_news_articles
  where id = requested_article_id
    and status in ('submitted', 'in_review');
  if not found then
    raise exception using errcode = '22023', message = 'Only submitted articles can be returned for correction';
  end if;
  if article_author = (select auth.uid()) then
    raise exception using errcode = '42501', message = 'You cannot request corrections on your own article';
  end if;
  update public.idn_news_articles
  set status = 'needs_revision',
      reviewer_id = (select auth.uid()),
      review_note = trim(requested_note),
      updated_at = now()
  where id = requested_article_id;
  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'needs_revision', trim(requested_note));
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
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can publish articles';
  end if;
  update public.idn_news_articles
  set status = 'published',
      published_at = now(),
      updated_at = now()
  where id = requested_article_id
    and status = 'approved';
  if not found then
    raise exception using errcode = '22023', message = 'The article must be approved before publication';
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
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can unpublish articles';
  end if;
  update public.idn_news_articles
  set status = 'unpublished',
      published_at = null,
      updated_at = now()
  where id = requested_article_id
    and status = 'published';
  if not found then
    raise exception using errcode = '22023', message = 'Only published articles can be unpublished';
  end if;
  insert into public.idn_article_approvals (article_id, actor_id, decision, note)
  values (requested_article_id, (select auth.uid()), 'unpublished', 'Article removed from public newsroom');
  return jsonb_build_object('article_id', requested_article_id, 'status', 'unpublished');
end;
$$;

drop function if exists public.idn_get_pending_articles();
create function public.idn_get_pending_articles()
returns table (
  id uuid,
  title text,
  summary text,
  body text,
  category text,
  image_url text,
  video_url text,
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
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'CEO/admin access is required for article review';
  end if;
  return query
  select a.id, a.title, a.summary, a.body, a.category, a.image_url, a.video_url,
         a.status, a.author_id, p.full_name, a.created_at, a.review_note
  from public.idn_news_articles a
  left join public.profiles p on p.id = a.author_id
  where a.status in ('submitted', 'in_review', 'approved')
  order by a.created_at asc;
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
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'CEO/admin access is required for the worker directory';
  end if;
  return query
  select w.user_id, p.full_name, d.name, w.title, w.role, w.status, w.created_at
  from public.idn_workers w
  join public.profiles p on p.id = w.user_id
  join public.idn_departments d on d.id = w.department_id
  order by w.created_at desc;
end;
$$;

create or replace function public.idn_get_article_approval_history(requested_article_id uuid)
returns table (
  decision text,
  note text,
  actor_name text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_admin_role())
    and not exists (
      select 1 from public.idn_news_articles a
      where a.id = requested_article_id
        and a.author_id = (select auth.uid())
    ) then
    raise exception using errcode = '42501', message = 'Only the article author or CEO/admin can read its history';
  end if;
  return query
  select h.decision, h.note, p.full_name, h.created_at
  from public.idn_article_approvals h
  left join public.profiles p on p.id = h.actor_id
  where h.article_id = requested_article_id
  order by h.created_at desc;
end;
$$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'idn-news-media',
  'idn-news-media',
  true,
  52428800,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'video/mp4', 'video/webm']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

alter table storage.objects enable row level security;

drop policy if exists "IDN newsroom media upload" on storage.objects;
create policy "IDN newsroom media upload"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'idn-news-media'
    and (select idn_private.has_editor_role())
    and (
      (select idn_private.has_admin_role())
      or (storage.foldername(name))[1] = (select auth.uid())::text
    )
  );

drop policy if exists "IDN newsroom media update" on storage.objects;
create policy "IDN newsroom media update"
  on storage.objects for update
  to authenticated
  using (
    bucket_id = 'idn-news-media'
    and (select idn_private.has_editor_role())
    and (
      (select idn_private.has_admin_role())
      or (storage.foldername(name))[1] = (select auth.uid())::text
    )
  )
  with check (
    bucket_id = 'idn-news-media'
    and (select idn_private.has_editor_role())
    and (
      (select idn_private.has_admin_role())
      or (storage.foldername(name))[1] = (select auth.uid())::text
    )
  );

drop policy if exists "IDN newsroom media delete" on storage.objects;
create policy "IDN newsroom media delete"
  on storage.objects for delete
  to authenticated
  using (
    bucket_id = 'idn-news-media'
    and (select idn_private.has_editor_role())
    and (
      (select idn_private.has_admin_role())
      or (storage.foldername(name))[1] = (select auth.uid())::text
    )
  );

revoke all on function public.idn_register_worker(uuid, uuid, text, public.idn_role, text) from public, anon;
revoke all on function public.idn_update_worker_status(uuid, text) from public, anon;
revoke all on function public.idn_assign_task(uuid, text, text, timestamptz) from public, anon;
revoke all on function public.idn_submit_task(uuid, text, text) from public, anon;
revoke all on function public.idn_update_task_status(uuid, text, text) from public, anon;
revoke all on function public.idn_create_article(text, text, text, text, text, text) from public, anon;
revoke all on function public.idn_update_article_draft(uuid, text, text, text, text, text, text) from public, anon;
revoke all on function public.idn_submit_article_for_review(uuid) from public, anon;
revoke all on function public.idn_approve_article(uuid, text) from public, anon;
revoke all on function public.idn_reject_article(uuid, text) from public, anon;
revoke all on function public.idn_request_article_correction(uuid, text) from public, anon;
revoke all on function public.idn_publish_article(uuid) from public, anon;
revoke all on function public.idn_unpublish_article(uuid) from public, anon;
revoke all on function public.idn_get_pending_articles() from public, anon;
revoke all on function public.idn_get_worker_directory() from public, anon;
revoke all on function public.idn_get_article_approval_history(uuid) from public, anon;

grant execute on function public.idn_register_worker(uuid, uuid, text, public.idn_role, text) to authenticated;
grant execute on function public.idn_update_worker_status(uuid, text) to authenticated;
grant execute on function public.idn_assign_task(uuid, text, text, timestamptz) to authenticated;
grant execute on function public.idn_submit_task(uuid, text, text) to authenticated;
grant execute on function public.idn_update_task_status(uuid, text, text) to authenticated;
grant execute on function public.idn_create_article(text, text, text, text, text, text) to authenticated;
grant execute on function public.idn_update_article_draft(uuid, text, text, text, text, text, text) to authenticated;
grant execute on function public.idn_submit_article_for_review(uuid) to authenticated;
grant execute on function public.idn_approve_article(uuid, text) to authenticated;
grant execute on function public.idn_reject_article(uuid, text) to authenticated;
grant execute on function public.idn_request_article_correction(uuid, text) to authenticated;
grant execute on function public.idn_publish_article(uuid) to authenticated;
grant execute on function public.idn_unpublish_article(uuid) to authenticated;
grant execute on function public.idn_get_pending_articles() to authenticated;
grant execute on function public.idn_get_worker_directory() to authenticated;

create or replace function public.idn_update_breaking_news(
  requested_text text,
  requested_enabled boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_text text := trim(requested_text);
begin
  if not (select idn_private.has_admin_role()) then
    raise exception using errcode = '42501', message = 'Only active CEO/admin accounts can manage breaking news';
  end if;

  if char_length(clean_text) > 500 then
    raise exception using errcode = '22023', message = 'Breaking-news text cannot exceed 500 characters';
  end if;

  if requested_enabled and clean_text = '' then
    raise exception using errcode = '22023', message = 'Breaking-news text is required when enabled';
  end if;

  insert into public.idn_site_settings (key, value, updated_by)
  values (
    'breaking_news',
    jsonb_build_object('enabled', requested_enabled, 'text', clean_text),
    (select auth.uid())
  )
  on conflict (key)
  do update set
    value = excluded.value,
    updated_by = excluded.updated_by,
    updated_at = now();

  return jsonb_build_object('enabled', requested_enabled, 'text', clean_text);
end;
$$;

revoke all on function public.idn_update_breaking_news(text, boolean) from public, anon;
grant execute on function public.idn_update_breaking_news(text, boolean) to authenticated;
grant execute on function public.idn_get_article_approval_history(uuid) to authenticated;

drop policy if exists "Public read breaking-news setting" on public.idn_site_settings;
create policy "Public read breaking-news setting"
  on public.idn_site_settings for select
  to anon, authenticated
  using (key = 'breaking_news');
