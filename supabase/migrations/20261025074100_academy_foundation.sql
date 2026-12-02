create table if not exists public.idn_education_levels (
  id text primary key,
  label text not null unique,
  sort_order integer not null unique
);

create table if not exists public.idn_curriculum_versions (
  id text primary key,
  label text not null unique,
  version_year integer,
  source_url text,
  verification_status text not null default 'pending'
    check (verification_status in ('pending', 'verified', 'rejected')),
  verified_by uuid references auth.users (id),
  verified_at timestamptz,
  check (
    (verification_status = 'verified' and verified_by is not null and verified_at is not null)
    or verification_status != 'verified'
  )
);

create table if not exists public.idn_exam_boards (
  id text primary key,
  label text not null unique,
  source_url text not null
);

create table if not exists public.idn_subjects (
  id text primary key,
  label text not null unique,
  subject_group text not null
    check (subject_group in ('core', 'science', 'humanities', 'business', 'technology', 'vocational', 'language', 'other'))
);

create table if not exists public.idn_syllabi (
  id uuid primary key default gen_random_uuid(),
  education_level_id text not null references public.idn_education_levels (id),
  curriculum_version_id text references public.idn_curriculum_versions (id),
  exam_board_id text references public.idn_exam_boards (id),
  subject_id text not null references public.idn_subjects (id),
  syllabus_year integer,
  academic_session text,
  source_title text not null,
  source_url text not null,
  source_checked_at timestamptz,
  verification_status text not null default 'pending'
    check (verification_status in ('pending', 'verified', 'rejected')),
  topic_list_complete boolean not null default false,
  verified_by uuid references auth.users (id),
  verified_at timestamptz,
  publication_status text not null default 'draft'
    check (publication_status in ('draft', 'published', 'archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (verification_status = 'verified' and verified_by is not null and verified_at is not null)
    or verification_status != 'verified'
  ),
  check (
    publication_status != 'published'
    or (verification_status = 'verified' and topic_list_complete)
  )
);

create unique index if not exists idn_syllabi_current_unique
  on public.idn_syllabi (
    education_level_id,
    coalesce(curriculum_version_id, ''),
    coalesce(exam_board_id, ''),
    subject_id,
    coalesce(syllabus_year, 0),
    coalesce(academic_session, '')
  );

create table if not exists public.idn_topics (
  id uuid primary key default gen_random_uuid(),
  syllabus_id uuid not null references public.idn_syllabi (id) on delete cascade,
  parent_topic_id uuid references public.idn_topics (id) on delete cascade,
  section_label text not null,
  title text not null,
  sort_order integer not null,
  prerequisite_topic_ids uuid[] not null default '{}',
  verification_status text not null default 'pending'
    check (verification_status in ('pending', 'verified', 'rejected')),
  publication_status text not null default 'draft'
    check (publication_status in ('draft', 'published', 'archived')),
  created_at timestamptz not null default now(),
  unique (syllabus_id, parent_topic_id, sort_order),
  check (publication_status != 'published' or verification_status = 'verified')
);

create table if not exists public.idn_lessons (
  id uuid primary key default gen_random_uuid(),
  topic_id uuid not null references public.idn_topics (id) on delete cascade,
  title text not null,
  lesson_number integer not null,
  estimated_minutes integer not null check (estimated_minutes between 1 and 600),
  prerequisite_knowledge text[] not null default '{}',
  learning_objectives text[] not null default '{}',
  content jsonb not null default '{}'::jsonb,
  video_url text,
  video_transcript text,
  video_status text not null default 'unavailable'
    check (video_status in ('available', 'unavailable')),
  publication_status text not null default 'draft'
    check (publication_status in ('draft', 'in_review', 'published', 'archived')),
  review_status text not null default 'pending'
    check (review_status in ('pending', 'approved', 'rejected')),
  reviewed_by uuid references auth.users (id),
  reviewed_at timestamptz,
  revision integer not null default 1 check (revision > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (topic_id, lesson_number),
  check (
    (review_status = 'approved' and reviewed_by is not null and reviewed_at is not null)
    or review_status != 'approved'
  ),
  check (video_status != 'available' or video_url is not null)
);

create table if not exists public.idn_questions (
  id uuid primary key default gen_random_uuid(),
  lesson_id uuid not null references public.idn_lessons (id) on delete cascade,
  question_type text not null
    check (question_type in ('multiple_choice', 'short_answer', 'essay', 'calculation')),
  difficulty text not null check (difficulty in ('easy', 'intermediate', 'challenging')),
  prompt text not null,
  choices jsonb not null default '[]'::jsonb,
  explanation text not null,
  marks numeric(6,2) not null default 1 check (marks > 0),
  source_title text not null,
  source_url text,
  reuse_status text not null
    check (reuse_status in ('original', 'licensed', 'permission_required', 'public_domain')),
  review_status text not null default 'pending'
    check (review_status in ('pending', 'approved', 'rejected')),
  reviewed_by uuid references auth.users (id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check (
    (review_status = 'approved' and reviewed_by is not null and reviewed_at is not null)
    or review_status != 'approved'
  ),
  check (
    question_type != 'multiple_choice'
    or case
      when jsonb_typeof(choices) = 'array' then jsonb_array_length(choices) >= 2
      else false
    end
  )
);

create table if not exists idn_private.idn_question_keys (
  question_id uuid primary key references public.idn_questions (id) on delete cascade,
  answer_key jsonb not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.idn_assignments (
  id uuid primary key default gen_random_uuid(),
  lesson_id uuid not null references public.idn_lessons (id) on delete cascade,
  title text not null,
  instructions text not null,
  rubric jsonb not null,
  total_marks numeric(7,2) not null check (total_marks > 0),
  suggested_minutes integer not null check (suggested_minutes between 1 and 10080),
  due_at timestamptz,
  attempt_limit integer not null default 1 check (attempt_limit > 0),
  model_answer text,
  publication_status text not null default 'draft'
    check (publication_status in ('draft', 'published', 'archived')),
  review_status text not null default 'pending'
    check (review_status in ('pending', 'approved', 'rejected')),
  reviewed_by uuid references auth.users (id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check (
    (review_status = 'approved' and reviewed_by is not null and reviewed_at is not null)
    or review_status != 'approved'
  )
);

create table if not exists public.idn_assignment_submissions (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.idn_assignments (id) on delete cascade,
  student_id uuid not null references auth.users (id) on delete cascade,
  response jsonb not null default '{}'::jsonb,
  status text not null default 'in_progress'
    check (status in ('in_progress', 'submitted', 'graded')),
  submitted_at timestamptz,
  score numeric(7,2),
  feedback text,
  feedback_type text not null default 'none'
    check (feedback_type in ('none', 'automated', 'teacher_reviewed')),
  graded_by uuid references auth.users (id),
  graded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    feedback_type != 'teacher_reviewed'
    or (graded_by is not null and graded_at is not null and status = 'graded')
  )
);

create table if not exists public.idn_lesson_progress (
  student_id uuid not null references auth.users (id) on delete cascade,
  lesson_id uuid not null references public.idn_lessons (id) on delete cascade,
  completed_at timestamptz,
  last_opened_at timestamptz not null default now(),
  primary key (student_id, lesson_id)
);

create table if not exists public.idn_practice_attempts (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users (id) on delete cascade,
  lesson_id uuid not null references public.idn_lessons (id) on delete cascade,
  status text not null default 'in_progress'
    check (status in ('in_progress', 'submitted')),
  score numeric(7,2),
  total_marks numeric(7,2),
  started_at timestamptz not null default now(),
  submitted_at timestamptz,
  check (
    (status = 'submitted' and submitted_at is not null and score is not null and total_marks is not null)
    or status = 'in_progress'
  )
);

create table if not exists public.idn_practice_responses (
  attempt_id uuid not null references public.idn_practice_attempts (id) on delete cascade,
  question_id uuid not null references public.idn_questions (id) on delete cascade,
  response jsonb not null,
  is_correct boolean not null,
  awarded_marks numeric(6,2) not null,
  answered_at timestamptz not null default now(),
  primary key (attempt_id, question_id)
);

create table if not exists public.idn_content_audit (
  id bigint generated always as identity primary key,
  actor_id uuid references auth.users (id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.idn_lesson_revisions (
  id bigint generated always as identity primary key,
  lesson_id uuid not null references public.idn_lessons (id) on delete cascade,
  revision integer not null,
  content_snapshot jsonb not null,
  actor_id uuid references auth.users (id),
  created_at timestamptz not null default now(),
  unique (lesson_id, revision)
);

alter table public.idn_education_levels enable row level security;
alter table public.idn_curriculum_versions enable row level security;
alter table public.idn_exam_boards enable row level security;
alter table public.idn_subjects enable row level security;
alter table public.idn_syllabi enable row level security;
alter table public.idn_topics enable row level security;
alter table public.idn_lessons enable row level security;
alter table public.idn_questions enable row level security;
alter table idn_private.idn_question_keys enable row level security;
alter table public.idn_assignments enable row level security;
alter table public.idn_assignment_submissions enable row level security;
alter table public.idn_lesson_progress enable row level security;
alter table public.idn_practice_attempts enable row level security;
alter table public.idn_practice_responses enable row level security;
alter table public.idn_content_audit enable row level security;
alter table public.idn_lesson_revisions enable row level security;

create or replace function idn_private.can_access_published_lesson(requested_lesson_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select idn_private.is_verified_user())
    and exists (
      select 1
      from public.idn_lessons l
      join public.idn_topics t on t.id = l.topic_id
      join public.idn_syllabi s on s.id = t.syllabus_id
      where l.id = requested_lesson_id
        and l.publication_status = 'published'
        and l.review_status = 'approved'
        and t.publication_status = 'published'
        and t.verification_status = 'verified'
        and s.publication_status = 'published'
        and s.verification_status = 'verified'
    );
$$;

revoke all on function idn_private.can_access_published_lesson(uuid) from public;
grant execute on function idn_private.can_access_published_lesson(uuid) to authenticated;

create or replace function idn_private.has_content_role()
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

revoke all on function idn_private.has_content_role() from public;
grant execute on function idn_private.has_content_role() to authenticated;
grant usage on schema idn_private to anon;
grant execute on function idn_private.has_content_role() to anon;
grant usage on schema idn_private to authenticated;

revoke all on all tables in schema idn_private from public, anon, authenticated;

do $$
declare
  table_name text;
  public_tables text[] := array[
    'idn_education_levels', 'idn_curriculum_versions', 'idn_exam_boards',
    'idn_subjects', 'idn_syllabi', 'idn_topics', 'idn_lessons',
    'idn_questions', 'idn_assignments', 'idn_assignment_submissions',
    'idn_lesson_progress', 'idn_practice_attempts', 'idn_practice_responses',
    'idn_content_audit', 'idn_lesson_revisions'
  ];
begin
  foreach table_name in array public_tables loop
    execute format('revoke all on public.%I from public, anon, authenticated', table_name);
  end loop;
end;
$$;

grant select on public.idn_education_levels, public.idn_curriculum_versions,
  public.idn_exam_boards, public.idn_subjects to anon, authenticated;
grant select on public.idn_syllabi, public.idn_topics, public.idn_lessons to anon, authenticated;
grant select on public.idn_questions, public.idn_assignments to authenticated;
grant select, insert, update on public.idn_lesson_progress to authenticated;
grant select on public.idn_assignment_submissions to authenticated;
grant insert (assignment_id, student_id, response, status, submitted_at)
  on public.idn_assignment_submissions to authenticated;
grant update (response, status, submitted_at, updated_at)
  on public.idn_assignment_submissions to authenticated;
grant update (score, feedback, feedback_type, graded_by, graded_at)
  on public.idn_assignment_submissions to authenticated;
grant select on public.idn_practice_attempts, public.idn_practice_responses to authenticated;
grant insert, update, delete on public.idn_syllabi, public.idn_topics,
  public.idn_lessons, public.idn_questions, public.idn_assignments to authenticated;
grant select on public.idn_content_audit to authenticated;
grant select on public.idn_lesson_revisions to authenticated;
grant select, insert, update, delete on table idn_private.idn_question_keys to authenticated;
grant insert, update on public.idn_curriculum_versions to authenticated;

drop policy if exists "Read education levels" on public.idn_education_levels;
create policy "Read education levels" on public.idn_education_levels
  for select to anon, authenticated using (true);

drop policy if exists "Read curriculum versions" on public.idn_curriculum_versions;
create policy "Read curriculum versions" on public.idn_curriculum_versions
  for select to anon, authenticated using (true);

drop policy if exists "Content managers manage curriculum versions" on public.idn_curriculum_versions;
create policy "Content managers manage curriculum versions" on public.idn_curriculum_versions
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

drop policy if exists "Read examination boards" on public.idn_exam_boards;
create policy "Read examination boards" on public.idn_exam_boards
  for select to anon, authenticated using (true);

drop policy if exists "Read subjects" on public.idn_subjects;
create policy "Read subjects" on public.idn_subjects
  for select to anon, authenticated using (true);

drop policy if exists "Read verified published syllabi" on public.idn_syllabi;
create policy "Read verified published syllabi" on public.idn_syllabi
  for select to anon, authenticated
  using (
    (publication_status = 'published' and verification_status = 'verified')
    or (select idn_private.has_content_role())
  );

drop policy if exists "Content managers manage syllabi" on public.idn_syllabi;
create policy "Content managers manage syllabi" on public.idn_syllabi
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

create or replace function idn_private.prevent_unverified_syllabus_publish()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.publication_status = 'published'
     and (
       new.verification_status != 'verified'
       or not new.topic_list_complete
       or new.verified_by is null
       or new.verified_at is null
       or new.source_checked_at is null
       or nullif(trim(new.source_title), '') is null
       or nullif(trim(new.source_url), '') is null
     ) then
    raise exception 'A syllabus needs verified source details and a complete reviewed topic list before publication';
  end if;
  return new;
end;
$$;

revoke all on function idn_private.prevent_unverified_syllabus_publish() from public;
grant execute on function idn_private.prevent_unverified_syllabus_publish() to authenticated;

drop trigger if exists idn_syllabus_verification_before_publish on public.idn_syllabi;
create trigger idn_syllabus_verification_before_publish
  before insert or update of publication_status, verification_status, topic_list_complete,
    verified_by, verified_at, source_checked_at, source_title, source_url
  on public.idn_syllabi
  for each row execute function idn_private.prevent_unverified_syllabus_publish();

drop policy if exists "Content managers read lesson revisions" on public.idn_lesson_revisions;
create policy "Content managers read lesson revisions" on public.idn_lesson_revisions
  for select to authenticated
  using ((select idn_private.has_content_role()));

drop policy if exists "Read topics on published syllabi" on public.idn_topics;
create policy "Read topics on published syllabi" on public.idn_topics
  for select to anon, authenticated
  using (
    (
      publication_status = 'published'
      and verification_status = 'verified'
      and exists (
        select 1 from public.idn_syllabi s
        where s.id = syllabus_id
          and s.publication_status = 'published'
          and s.verification_status = 'verified'
      )
    )
    or (select idn_private.has_content_role())
  );

drop policy if exists "Content managers manage topics" on public.idn_topics;
create policy "Content managers manage topics" on public.idn_topics
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

create or replace function idn_private.prevent_unverified_topic_publish()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.publication_status = 'published'
     and (
       new.verification_status != 'verified'
       or not exists (
         select 1 from public.idn_syllabi s
         where s.id = new.syllabus_id
           and s.verification_status = 'verified'
           and s.publication_status = 'published'
       )
     ) then
    raise exception 'A topic requires a verified, published syllabus before publication';
  end if;
  return new;
end;
$$;

revoke all on function idn_private.prevent_unverified_topic_publish() from public;
grant execute on function idn_private.prevent_unverified_topic_publish() to authenticated;

drop trigger if exists idn_topic_verification_before_publish on public.idn_topics;
create trigger idn_topic_verification_before_publish
  before insert or update of publication_status, verification_status, syllabus_id
  on public.idn_topics
  for each row execute function idn_private.prevent_unverified_topic_publish();

drop policy if exists "Read published lessons" on public.idn_lessons;
create policy "Read published lessons" on public.idn_lessons
  for select to anon, authenticated
  using (
    (
      publication_status = 'published'
      and review_status = 'approved'
      and exists (
        select 1 from public.idn_topics t
        join public.idn_syllabi s on s.id = t.syllabus_id
        where t.id = topic_id
          and t.publication_status = 'published'
          and t.verification_status = 'verified'
          and s.publication_status = 'published'
          and s.verification_status = 'verified'
      )
    )
    or (select idn_private.has_content_role())
  );

drop policy if exists "Content managers manage lessons" on public.idn_lessons;
create policy "Content managers manage lessons" on public.idn_lessons
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

drop policy if exists "Read questions for published lessons" on public.idn_questions;
drop policy if exists "Content managers read questions" on public.idn_questions;
create policy "Content managers read questions" on public.idn_questions
  for select to authenticated
  using ((select idn_private.has_content_role()));

drop policy if exists "Content managers manage questions" on public.idn_questions;
create policy "Content managers manage questions" on public.idn_questions
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

drop policy if exists "Content managers manage answer keys" on idn_private.idn_question_keys;
create policy "Content managers manage answer keys" on idn_private.idn_question_keys
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

drop policy if exists "Read published assignments" on public.idn_assignments;
drop policy if exists "Content managers read assignments" on public.idn_assignments;
create policy "Content managers read assignments" on public.idn_assignments
  for select to authenticated
  using ((select idn_private.has_content_role()));

drop policy if exists "Content managers manage assignments" on public.idn_assignments;
create policy "Content managers manage assignments" on public.idn_assignments
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

drop policy if exists "Students read own progress" on public.idn_lesson_progress;
create policy "Students read own progress" on public.idn_lesson_progress
  for select to authenticated
  using (
    student_id = (select auth.uid())
    and (select idn_private.can_access_published_lesson(lesson_id))
  );

drop policy if exists "Students create own progress" on public.idn_lesson_progress;
create policy "Students create own progress" on public.idn_lesson_progress
  for insert to authenticated
  with check (
    student_id = (select auth.uid())
    and (select idn_private.can_access_published_lesson(lesson_id))
  );

drop policy if exists "Students update own progress" on public.idn_lesson_progress;
create policy "Students update own progress" on public.idn_lesson_progress
  for update to authenticated
  using (
    student_id = (select auth.uid())
    and (select idn_private.can_access_published_lesson(lesson_id))
  )
  with check (
    student_id = (select auth.uid())
    and (select idn_private.can_access_published_lesson(lesson_id))
  );

drop policy if exists "Students read own submissions" on public.idn_assignment_submissions;
create policy "Students read own submissions" on public.idn_assignment_submissions
  for select to authenticated
  using (
    student_id = (select auth.uid())
    and (select idn_private.is_verified_user())
  );

drop policy if exists "Students create own submissions" on public.idn_assignment_submissions;
create policy "Students create own submissions" on public.idn_assignment_submissions
  for insert to authenticated
  with check (
    student_id = (select auth.uid())
    and (select idn_private.is_verified_user())
    and exists (
      select 1 from public.idn_assignments a
      where a.id = assignment_id
        and a.publication_status = 'published'
        and a.review_status = 'approved'
    )
    and status in ('in_progress', 'submitted')
    and feedback_type = 'none'
    and score is null
    and feedback is null
    and graded_by is null
    and graded_at is null
  );

drop policy if exists "Students update own submissions" on public.idn_assignment_submissions;
create policy "Students update own submissions" on public.idn_assignment_submissions
  for update to authenticated
  using (
    student_id = (select auth.uid())
    and status = 'in_progress'
    and (select idn_private.is_verified_user())
  )
  with check (
    student_id = (select auth.uid())
    and (select idn_private.is_verified_user())
    and exists (
      select 1 from public.idn_assignments a
      where a.id = assignment_id
        and a.publication_status = 'published'
        and a.review_status = 'approved'
    )
    and status in ('in_progress', 'submitted')
    and feedback_type = 'none'
    and score is null
    and feedback is null
    and graded_by is null
    and graded_at is null
  );

drop policy if exists "Content managers review submissions" on public.idn_assignment_submissions;
create policy "Content managers review submissions" on public.idn_assignment_submissions
  for all to authenticated
  using ((select idn_private.has_content_role()))
  with check ((select idn_private.has_content_role()));

create or replace function idn_private.set_assignment_review_metadata()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'graded' and old.status != 'graded' then
    if not (select idn_private.has_content_role()) then
      raise exception using errcode = '42501', message = 'Only authorised content reviewers may grade submissions';
    end if;
    if nullif(trim(new.feedback), '') is null then
      raise exception using errcode = '22023', message = 'Teacher-reviewed work requires written feedback';
    end if;
    if new.score is null or new.score < 0 or new.score > (
      select a.total_marks
      from public.idn_assignments a
      where a.id = new.assignment_id
    ) then
      raise exception using errcode = '22023', message = 'The grade must be within the assignment mark total';
    end if;
    new.feedback_type := 'teacher_reviewed';
    new.graded_by := (select auth.uid());
    new.graded_at := now();
  elsif old.status = 'graded' and new.status = 'graded'
    and (
      new.score is distinct from old.score
      or new.feedback is distinct from old.feedback
      or new.feedback_type is distinct from old.feedback_type
      or new.graded_by is distinct from old.graded_by
      or new.graded_at is distinct from old.graded_at
    ) then
    raise exception using errcode = '22023', message = 'Graded feedback is immutable; use an audited regrade workflow';
  elsif old.status = 'graded' and new.status != 'graded' then
    raise exception using errcode = '22023', message = 'A graded submission cannot be reopened by editing its result';
  end if;
  return new;
end;
$$;

revoke all on function idn_private.set_assignment_review_metadata() from public;
grant execute on function idn_private.set_assignment_review_metadata() to authenticated;

drop trigger if exists idn_submission_review_metadata on public.idn_assignment_submissions;
create trigger idn_submission_review_metadata
  before update on public.idn_assignment_submissions
  for each row execute function idn_private.set_assignment_review_metadata();

drop policy if exists "Students read own practice attempts" on public.idn_practice_attempts;
create policy "Students read own practice attempts" on public.idn_practice_attempts
  for select to authenticated
  using (
    student_id = (select auth.uid())
    and (select idn_private.is_verified_user())
  );

drop policy if exists "Students read own practice responses" on public.idn_practice_responses;
create policy "Students read own practice responses" on public.idn_practice_responses
  for select to authenticated
  using (
    exists (
      select 1 from public.idn_practice_attempts a
      where a.id = attempt_id
        and a.student_id = (select auth.uid())
        and a.status = 'submitted'
        and (select idn_private.can_access_published_lesson(a.lesson_id))
    )
  );

drop policy if exists "Content managers read audit log" on public.idn_content_audit;
create policy "Content managers read audit log" on public.idn_content_audit
  for select to authenticated using ((select idn_private.has_content_role()));

create or replace function idn_private.prevent_incomplete_lesson_publish()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  syllabus_verified boolean;
  approved_question_count integer;
  approved_assignment_count integer;
begin
  if new.publication_status != 'published' then
    return new;
  end if;

  if new.review_status != 'approved' or new.reviewed_by is null or new.reviewed_at is null then
    raise exception 'A lesson requires recorded reviewer approval before publication';
  end if;

  if jsonb_typeof(new.content -> 'introduction') != 'string'
     or length(trim(new.content ->> 'introduction')) < 80
     or jsonb_typeof(new.content -> 'key_terms') is distinct from 'array'
     or new.content -> 'key_terms' = '[]'::jsonb
     or jsonb_typeof(new.content -> 'teaching_notes') is distinct from 'array'
     or new.content -> 'teaching_notes' = '[]'::jsonb
     or jsonb_typeof(new.content -> 'worked_examples') is distinct from 'array'
     or new.content -> 'worked_examples' = '[]'::jsonb
     or jsonb_typeof(new.content -> 'summary') != 'string'
     or jsonb_typeof(new.content -> 'key_points') is distinct from 'array'
     or new.content -> 'key_points' = '[]'::jsonb
     or jsonb_typeof(new.content -> 'further_learning') is distinct from 'array'
     or new.content -> 'further_learning' = '[]'::jsonb then
    raise exception 'Lesson teaching notes, examples, summary, key points, and references are incomplete';
  end if;

  select s.verification_status = 'verified'
      and s.publication_status = 'published'
      and t.publication_status = 'published'
    into syllabus_verified
  from public.idn_topics t
  join public.idn_syllabi s on s.id = t.syllabus_id
  where t.id = new.topic_id
    and t.verification_status = 'verified';

  if not coalesce(syllabus_verified, false) then
    raise exception 'A lesson cannot be published against an unverified syllabus and topic';
  end if;

  select count(*) into approved_question_count
  from public.idn_questions q
  join idn_private.idn_question_keys k on k.question_id = q.id
  where q.lesson_id = new.id
    and q.review_status = 'approved'
    and jsonb_typeof(k.answer_key) = 'object'
    and jsonb_typeof(k.answer_key -> 'choice_index') = 'number'
    and case
      when (k.answer_key ->> 'choice_index') ~ '^[0-9]+$'
        and jsonb_typeof(q.choices) = 'array'
      then (k.answer_key ->> 'choice_index')::integer < jsonb_array_length(q.choices)
      else false
    end;

  select count(*) into approved_assignment_count
  from public.idn_assignments a
  where a.lesson_id = new.id
    and a.publication_status = 'published'
    and a.review_status = 'approved'
    and jsonb_typeof(a.rubric) = 'array'
    and jsonb_array_length(a.rubric) > 0;

  if approved_question_count < 3 or approved_assignment_count < 1 then
    raise exception 'A lesson requires three reviewed questions with answer keys and one reviewed assignment rubric';
  end if;

  return new;
end;
$$;

revoke all on function idn_private.prevent_incomplete_lesson_publish() from public;
grant execute on function idn_private.prevent_incomplete_lesson_publish() to authenticated;

drop trigger if exists idn_lesson_completeness_before_publish on public.idn_lessons;
create trigger idn_lesson_completeness_before_publish
  before insert or update of publication_status, review_status, reviewed_by, reviewed_at, content
  on public.idn_lessons
  for each row execute function idn_private.prevent_incomplete_lesson_publish();

create or replace function idn_private.prevent_incomplete_assignment_publish()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rubric_total numeric(7,2);
  rubric_count integer;
begin
  if new.publication_status != 'published' then
    return new;
  end if;

  if new.review_status != 'approved' or new.reviewed_by is null or new.reviewed_at is null then
    raise exception 'An assignment requires recorded reviewer approval before publication';
  end if;

  if length(trim(new.instructions)) < 40
     or jsonb_typeof(new.rubric) is distinct from 'array'
     or new.rubric = '[]'::jsonb
     or nullif(trim(new.model_answer), '') is null then
    raise exception 'Published assignments require clear instructions, a marking rubric, and a model answer';
  end if;

  select
    sum((criterion ->> 'marks')::numeric),
    count(*)
  into rubric_total, rubric_count
  from jsonb_array_elements(new.rubric) as criterion
  where jsonb_typeof(criterion) = 'object'
    and jsonb_typeof(criterion -> 'marks') = 'number'
    and nullif(trim(criterion ->> 'criterion'), '') is not null;

  if rubric_count != jsonb_array_length(new.rubric)
     or rubric_total is distinct from new.total_marks then
    raise exception 'The marking rubric must total the assignment marks';
  end if;

  return new;
end;
$$;

revoke all on function idn_private.prevent_incomplete_assignment_publish() from public;
grant execute on function idn_private.prevent_incomplete_assignment_publish() to authenticated;

drop trigger if exists idn_assignment_completeness_before_publish on public.idn_assignments;
create trigger idn_assignment_completeness_before_publish
  before insert or update of publication_status, review_status, reviewed_by, reviewed_at,
    instructions, rubric, total_marks, model_answer
  on public.idn_assignments
  for each row execute function idn_private.prevent_incomplete_assignment_publish();

create or replace function idn_private.audit_content_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.idn_content_audit (actor_id, action, entity_type, entity_id, details)
  values (
    (select auth.uid()),
    lower(tg_op),
    tg_table_name,
    coalesce(new.id, old.id),
    jsonb_build_object('changed_at', now())
  );
  return coalesce(new, old);
end;
$$;

revoke all on function idn_private.audit_content_change() from public;
grant execute on function idn_private.audit_content_change() to authenticated;

create or replace function idn_private.bump_lesson_revision()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if row(
    new.topic_id, new.title, new.lesson_number, new.estimated_minutes,
    new.prerequisite_knowledge, new.learning_objectives, new.content,
    new.video_url, new.video_transcript, new.video_status,
    new.publication_status, new.review_status, new.reviewed_by, new.reviewed_at
  ) is distinct from row(
    old.topic_id, old.title, old.lesson_number, old.estimated_minutes,
    old.prerequisite_knowledge, old.learning_objectives, old.content,
    old.video_url, old.video_transcript, old.video_status,
    old.publication_status, old.review_status, old.reviewed_by, old.reviewed_at
  ) then
    new.revision := old.revision + 1;
    new.updated_at := now();
  end if;
  return new;
end;
$$;

create or replace function idn_private.save_lesson_revision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.revision != old.revision then
    insert into public.idn_lesson_revisions (lesson_id, revision, content_snapshot, actor_id)
    values (old.id, old.revision, to_jsonb(old), (select auth.uid()));
  end if;
  return new;
end;
$$;

revoke all on function idn_private.bump_lesson_revision() from public;
revoke all on function idn_private.save_lesson_revision() from public;
grant execute on function idn_private.bump_lesson_revision() to authenticated;
grant execute on function idn_private.save_lesson_revision() to authenticated;

drop trigger if exists idn_lesson_revision_before_update on public.idn_lessons;
create trigger idn_lesson_revision_before_update
  before update on public.idn_lessons
  for each row execute function idn_private.bump_lesson_revision();

drop trigger if exists idn_lesson_revision_after_update on public.idn_lessons;
create trigger idn_lesson_revision_after_update
  after update on public.idn_lessons
  for each row execute function idn_private.save_lesson_revision();

create or replace function public.idn_get_content_completeness()
returns table (
  syllabus_id uuid,
  syllabus_source text,
  subject text,
  education_level text,
  topic_title text,
  lesson_id uuid,
  lesson_title text,
  completeness jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select idn_private.has_content_role()) then
    raise exception using errcode = '42501', message = 'Content-manager access is required';
  end if;

  return query
  select
    s.id,
    s.source_title,
    sub.label,
    level.label,
    t.title,
    l.id,
    l.title,
    jsonb_build_object(
      'syllabus_verified', s.verification_status = 'verified',
      'topic_list_complete', s.topic_list_complete,
      'topic_verified', coalesce(t.verification_status = 'verified', false),
      'full_notes_complete', coalesce(
        jsonb_typeof(l.content -> 'introduction') = 'string'
        and length(trim(l.content ->> 'introduction')) >= 80
        and jsonb_typeof(l.content -> 'key_terms') = 'array'
        and jsonb_typeof(l.content -> 'teaching_notes') = 'array',
        false
      ),
      'worked_examples_complete', coalesce(
        jsonb_typeof(l.content -> 'worked_examples') = 'array'
        and jsonb_array_length(case
          when jsonb_typeof(l.content -> 'worked_examples') = 'array'
          then l.content -> 'worked_examples'
          else '[]'::jsonb
        end) > 0,
        false
      ),
      'practice_questions_complete', (
        select count(*) >= 3
        from public.idn_questions q
        join idn_private.idn_question_keys k on k.question_id = q.id
        where q.lesson_id = l.id
          and q.review_status = 'approved'
          and jsonb_typeof(k.answer_key -> 'choice_index') = 'number'
      ),
      'answer_key_checked', (
        select count(*) >= 3
        from public.idn_questions q
        join idn_private.idn_question_keys k on k.question_id = q.id
        where q.lesson_id = l.id
          and q.review_status = 'approved'
          and jsonb_typeof(k.answer_key) = 'object'
          and jsonb_typeof(k.answer_key -> 'choice_index') = 'number'
      ),
      'assignment_and_rubric_complete', exists (
        select 1 from public.idn_assignments a
        where a.lesson_id = l.id
          and a.publication_status = 'published'
          and a.review_status = 'approved'
          and jsonb_typeof(a.rubric) = 'array'
          and jsonb_array_length(a.rubric) > 0
      ),
      'video_status', coalesce(l.video_status, 'not_created'),
      'reviewer_approved', coalesce(
        l.review_status = 'approved'
        and l.reviewed_by is not null
        and l.reviewed_at is not null,
        false
      ),
      'publication_status', coalesce(l.publication_status, 'not_created'),
      'lesson_complete', coalesce(
        s.verification_status = 'verified'
        and s.topic_list_complete
        and t.verification_status = 'verified'
        and jsonb_typeof(l.content -> 'introduction') = 'string'
        and length(trim(l.content ->> 'introduction')) >= 80
        and jsonb_typeof(l.content -> 'key_terms') = 'array'
        and jsonb_typeof(l.content -> 'teaching_notes') = 'array'
        and jsonb_typeof(l.content -> 'worked_examples') = 'array'
        and jsonb_array_length(case
          when jsonb_typeof(l.content -> 'worked_examples') = 'array'
          then l.content -> 'worked_examples'
          else '[]'::jsonb
        end) > 0
        and jsonb_typeof(l.content -> 'summary') = 'string'
        and jsonb_typeof(l.content -> 'key_points') = 'array'
        and jsonb_typeof(l.content -> 'further_learning') = 'array'
        and (
          select count(*) >= 3
          from public.idn_questions q
          join idn_private.idn_question_keys k on k.question_id = q.id
          where q.lesson_id = l.id and q.review_status = 'approved'
        )
        and exists (
          select 1 from public.idn_assignments a
          where a.lesson_id = l.id
            and a.publication_status = 'published'
            and a.review_status = 'approved'
            and jsonb_typeof(a.rubric) = 'array'
            and jsonb_array_length(a.rubric) > 0
        )
        and l.review_status = 'approved'
        and l.reviewed_by is not null
        and l.reviewed_at is not null,
        false
      )
    )
  from public.idn_syllabi s
  join public.idn_subjects sub on sub.id = s.subject_id
  join public.idn_education_levels level on level.id = s.education_level_id
  left join public.idn_topics t on t.syllabus_id = s.id
  left join public.idn_lessons l on l.topic_id = t.id
  order by sub.label, level.sort_order, t.sort_order, l.lesson_number;
end;
$$;

revoke all on function public.idn_get_content_completeness() from public, anon;
grant execute on function public.idn_get_content_completeness() to authenticated;

drop trigger if exists idn_syllabi_audit on public.idn_syllabi;
create trigger idn_syllabi_audit after insert or update or delete on public.idn_syllabi
  for each row execute function idn_private.audit_content_change();

drop trigger if exists idn_topics_audit on public.idn_topics;
create trigger idn_topics_audit after insert or update or delete on public.idn_topics
  for each row execute function idn_private.audit_content_change();

drop trigger if exists idn_lessons_audit on public.idn_lessons;
create trigger idn_lessons_audit after insert or update or delete on public.idn_lessons
  for each row execute function idn_private.audit_content_change();

drop trigger if exists idn_questions_audit on public.idn_questions;
create trigger idn_questions_audit after insert or update or delete on public.idn_questions
  for each row execute function idn_private.audit_content_change();

create or replace function idn_private.audit_question_key_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.idn_content_audit (actor_id, action, entity_type, entity_id, details)
  values (
    (select auth.uid()),
    lower(tg_op),
    'idn_question_keys',
    coalesce(new.question_id, old.question_id),
    jsonb_build_object('changed_at', now())
  );
  return coalesce(new, old);
end;
$$;

revoke all on function idn_private.audit_question_key_change() from public;
grant execute on function idn_private.audit_question_key_change() to authenticated;

drop trigger if exists idn_question_keys_audit on idn_private.idn_question_keys;
create trigger idn_question_keys_audit
  after insert or update or delete on idn_private.idn_question_keys
  for each row execute function idn_private.audit_question_key_change();

drop trigger if exists idn_assignments_audit on public.idn_assignments;
create trigger idn_assignments_audit after insert or update or delete on public.idn_assignments
  for each row execute function idn_private.audit_content_change();

drop trigger if exists idn_assignment_submissions_audit on public.idn_assignment_submissions;
create trigger idn_assignment_submissions_audit
  after insert or update or delete on public.idn_assignment_submissions
  for each row execute function idn_private.audit_content_change();

create or replace function public.idn_start_lesson_practice(requested_lesson_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_attempt_id uuid;
  question_payload jsonb;
begin
  if not (select idn_private.can_access_published_lesson(requested_lesson_id)) then
    raise exception using errcode = '42501', message = 'Lesson access is not available';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', q.id,
        'prompt', q.prompt,
        'choices', q.choices,
        'difficulty', q.difficulty,
        'marks', q.marks
      )
      order by q.created_at, q.id
    ),
    '[]'::jsonb
  )
  into question_payload
  from public.idn_questions q
  join idn_private.idn_question_keys k on k.question_id = q.id
  where q.lesson_id = requested_lesson_id
    and q.question_type = 'multiple_choice'
    and q.review_status = 'approved';

  if jsonb_array_length(question_payload) = 0 then
    raise exception using errcode = '22023', message = 'No reviewed practice questions are available';
  end if;

  insert into public.idn_practice_attempts (student_id, lesson_id, total_marks)
  values ((select auth.uid()), requested_lesson_id, 0)
  returning id into new_attempt_id;

  return jsonb_build_object(
    'attempt_id', new_attempt_id,
    'questions', question_payload
  );
end;
$$;

create or replace function public.idn_submit_practice_answer(
  requested_attempt_id uuid,
  requested_question_id uuid,
  submitted_response jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  attempt_row public.idn_practice_attempts%rowtype;
  question_row public.idn_questions%rowtype;
  correct_answer jsonb;
  choice_index integer;
  answer_is_correct boolean;
begin
  select * into attempt_row
  from public.idn_practice_attempts
  where id = requested_attempt_id
    and student_id = (select auth.uid())
    and status = 'in_progress'
  for update;

  if not found or not (select idn_private.can_access_published_lesson(attempt_row.lesson_id)) then
    raise exception using errcode = '42501', message = 'Practice attempt is not available';
  end if;

  if jsonb_typeof(submitted_response) != 'object'
     or jsonb_typeof(submitted_response -> 'choice_index') != 'number'
     or (submitted_response ->> 'choice_index') !~ '^[0-9]+$' then
    raise exception using errcode = '22023', message = 'Select one of the available answer choices';
  end if;

  choice_index := (submitted_response ->> 'choice_index')::integer;

  select q.*
  into question_row
  from public.idn_questions q
  join idn_private.idn_question_keys k on k.question_id = q.id
  where q.id = requested_question_id
    and q.lesson_id = attempt_row.lesson_id
    and q.question_type = 'multiple_choice'
    and q.review_status = 'approved';

  if not found then
    raise exception using errcode = '22023', message = 'Question is not part of this practice attempt';
  end if;

  select k.answer_key
  into correct_answer
  from idn_private.idn_question_keys k
  where k.question_id = requested_question_id;

  if choice_index < 0 or choice_index >= jsonb_array_length(question_row.choices) then
    raise exception using errcode = '22023', message = 'Selected answer is not a valid choice';
  end if;

  answer_is_correct := submitted_response -> 'choice_index' = correct_answer -> 'choice_index';

  insert into public.idn_practice_responses (
    attempt_id, question_id, response, is_correct, awarded_marks
  )
  values (
    requested_attempt_id,
    requested_question_id,
    submitted_response,
    answer_is_correct,
    case when answer_is_correct then question_row.marks else 0 end
  )
  on conflict (attempt_id, question_id) do update
    set response = excluded.response,
        is_correct = excluded.is_correct,
        awarded_marks = excluded.awarded_marks,
        answered_at = now();

  return jsonb_build_object('saved', true);
end;
$$;

create or replace function public.idn_finish_lesson_practice(requested_attempt_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  attempt_row public.idn_practice_attempts%rowtype;
  calculated_score numeric(7,2);
  calculated_total numeric(7,2);
begin
  select * into attempt_row
  from public.idn_practice_attempts
  where id = requested_attempt_id
    and student_id = (select auth.uid())
  for update;

  if not found or not (select idn_private.can_access_published_lesson(attempt_row.lesson_id)) then
    raise exception using errcode = '42501', message = 'Practice attempt is not available';
  end if;

  if attempt_row.status = 'submitted' then
    return jsonb_build_object(
      'score', attempt_row.score,
      'total_marks', attempt_row.total_marks,
      'submitted_at', attempt_row.submitted_at
    );
  end if;

  select
    coalesce(sum(case when r.is_correct then q.marks else 0 end), 0),
    coalesce(sum(q.marks), 0)
  into calculated_score, calculated_total
  from public.idn_questions q
  left join public.idn_practice_responses r
    on r.question_id = q.id and r.attempt_id = requested_attempt_id
  where q.lesson_id = attempt_row.lesson_id
    and q.question_type = 'multiple_choice'
    and q.review_status = 'approved';

  update public.idn_practice_attempts
  set status = 'submitted',
      score = calculated_score,
      total_marks = calculated_total,
      submitted_at = now()
  where id = requested_attempt_id;

  return jsonb_build_object(
    'score', calculated_score,
    'total_marks', calculated_total,
    'submitted_at', now()
  );
end;
$$;

create or replace function public.idn_get_practice_review(requested_attempt_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  attempt_row public.idn_practice_attempts%rowtype;
  response_payload jsonb;
begin
  select * into attempt_row
  from public.idn_practice_attempts
  where id = requested_attempt_id
    and student_id = (select auth.uid())
    and status = 'submitted';

  if not found or not (select idn_private.can_access_published_lesson(attempt_row.lesson_id)) then
    raise exception using errcode = '42501', message = 'Submitted practice review is not available';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'question_id', q.id,
        'prompt', q.prompt,
        'choices', q.choices,
        'response', r.response,
        'answer_key', k.answer_key,
        'is_correct', coalesce(r.is_correct, false),
        'explanation', q.explanation,
        'marks', q.marks
      )
      order by q.created_at, q.id
    ),
    '[]'::jsonb
  )
  into response_payload
  from public.idn_questions q
  join idn_private.idn_question_keys k on k.question_id = q.id
  left join public.idn_practice_responses r
    on r.question_id = q.id and r.attempt_id = requested_attempt_id
  where q.lesson_id = attempt_row.lesson_id
    and q.question_type = 'multiple_choice'
    and q.review_status = 'approved';

  return jsonb_build_object(
    'score', attempt_row.score,
    'total_marks', attempt_row.total_marks,
    'submitted_at', attempt_row.submitted_at,
    'questions', response_payload
  );
end;
$$;

revoke all on function public.idn_start_lesson_practice(uuid) from public, anon;
revoke all on function public.idn_submit_practice_answer(uuid, uuid, jsonb) from public, anon;
revoke all on function public.idn_finish_lesson_practice(uuid) from public, anon;
revoke all on function public.idn_get_practice_review(uuid) from public, anon;
grant execute on function public.idn_start_lesson_practice(uuid) to authenticated;
grant execute on function public.idn_submit_practice_answer(uuid, uuid, jsonb) to authenticated;
grant execute on function public.idn_finish_lesson_practice(uuid) to authenticated;
grant execute on function public.idn_get_practice_review(uuid) to authenticated;

insert into public.idn_education_levels (id, label, sort_order) values
  ('primary-1', 'Primary 1', 10),
  ('primary-2', 'Primary 2', 20),
  ('primary-3', 'Primary 3', 30),
  ('primary-4', 'Primary 4', 40),
  ('primary-5', 'Primary 5', 50),
  ('primary-6', 'Primary 6', 60),
  ('jss-1', 'Junior Secondary School 1', 70),
  ('jss-2', 'Junior Secondary School 2', 80),
  ('jss-3', 'Junior Secondary School 3', 90),
  ('sss-1', 'Senior Secondary School 1', 100),
  ('sss-2', 'Senior Secondary School 2', 110),
  ('sss-3', 'Senior Secondary School 3', 120),
  ('waec-preparation', 'WAEC preparation', 130),
  ('neco-preparation', 'NECO preparation', 140),
  ('jamb-utme-preparation', 'JAMB UTME preparation', 150),
  ('topic-revision', 'Topic-based revision', 160),
  ('mock-examinations', 'Mock examinations', 170)
on conflict (id) do update set label = excluded.label, sort_order = excluded.sort_order;

insert into public.idn_curriculum_versions (id, label, source_url, verification_status) values
  ('legacy-nigerian', 'Legacy Nigerian curriculum', 'https://nerdc.gov.ng/content_manager/curriculum.html', 'pending'),
  ('revised-senior-secondary', 'Revised Senior Secondary curriculum', 'https://nerdc.gov.ng/content_manager/curriculum.html', 'pending')
on conflict (id) do nothing;

insert into public.idn_exam_boards (id, label, source_url) values
  ('waec', 'WAEC', 'https://www.waecnigeria.org/'),
  ('neco', 'NECO', 'https://neco.gov.ng/'),
  ('jamb', 'JAMB UTME', 'https://ibass.jamb.gov.ng/')
on conflict (id) do nothing;

insert into public.idn_subjects (id, label, subject_group) values
  ('english-language', 'English Language', 'core'),
  ('general-mathematics', 'General Mathematics', 'core'),
  ('citizenship-heritage-studies', 'Citizenship and Heritage Studies', 'core'),
  ('digital-technologies', 'Digital Technologies', 'technology'),
  ('government', 'Government', 'humanities'),
  ('literature-in-english', 'Literature in English', 'humanities'),
  ('history', 'History', 'humanities'),
  ('biology', 'Biology', 'science'),
  ('chemistry', 'Chemistry', 'science'),
  ('physics', 'Physics', 'science'),
  ('economics', 'Economics', 'business')
on conflict (id) do nothing;

insert into public.idn_syllabi (
  education_level_id,
  exam_board_id,
  subject_id,
  source_title,
  source_url,
  source_checked_at,
  verification_status,
  publication_status
)
select
  'jamb-utme-preparation',
  'jamb',
  'government',
  'JAMB Integrated Brochure and Syllabus System (IBASS) — Government syllabus requires subject-level review',
  'https://ibass.jamb.gov.ng/',
  now(),
  'pending',
  'draft'
where not exists (
  select 1 from public.idn_syllabi
  where education_level_id = 'jamb-utme-preparation'
    and exam_board_id = 'jamb'
    and subject_id = 'government'
    and syllabus_year is null
    and academic_session is null
);

insert into public.idn_topics (
  syllabus_id,
  section_label,
  title,
  sort_order,
  verification_status,
  publication_status
)
select
  s.id,
  'Draft reference topic',
  'Federalism',
  1,
  'pending',
  'draft'
from public.idn_syllabi s
where s.education_level_id = 'jamb-utme-preparation'
  and s.exam_board_id = 'jamb'
  and s.subject_id = 'government'
  and not exists (
    select 1 from public.idn_topics t
    where t.syllabus_id = s.id and t.title = 'Federalism'
  );

insert into public.idn_lessons (
  topic_id,
  title,
  lesson_number,
  estimated_minutes,
  prerequisite_knowledge,
  learning_objectives,
  content,
  video_status,
  publication_status,
  review_status
)
select
  t.id,
  'Federalism: meaning, features, and how it works',
  1,
  45,
  array['Meaning of a constitution', 'Difference between central and local administration'],
  array[
    'Define federalism and distinguish it from a unitary system.',
    'Explain the constitutional features of a federation.',
    'Describe how a constitution allocates responsibilities between levels of government.',
    'Discuss potential benefits and coordination challenges of federalism.'
  ],
  $content$
  {
    "introduction": "A country must decide how public authority is organised. In a federation, the constitution shares governing powers between a national government and regional governments. This lesson introduces that arrangement, explains the features that make it federal, and considers why its design matters. It is original study material prepared as a draft; it is not a verified or complete JAMB syllabus.",
    "key_terms": [
      {"term": "Federalism", "definition": "A constitutional system in which governing authority is divided between a national government and regional governments, with each level exercising powers in its own right."},
      {"term": "Federation", "definition": "A country organised under a federal constitution."},
      {"term": "Constitution", "definition": "The fundamental legal framework that establishes public institutions, allocates their powers, and sets rules for how government operates."},
      {"term": "Constitutional division of powers", "definition": "The allocation of specified responsibilities to different levels of government by the constitution."},
      {"term": "Unitary system", "definition": "A system in which ultimate constitutional authority rests with the central government; local bodies exercise authority delegated to them by that centre."},
      {"term": "Intergovernmental relations", "definition": "The ways in which different levels of government communicate, coordinate, cooperate, or resolve disagreements."}
    ],
    "teaching_notes": [
      {
        "heading": "1. Why countries divide public authority",
        "paragraphs": [
          "Public institutions make decisions about matters such as national defence, local services, education, transport, and public health. If every decision is made only by one central authority, it may be difficult to account for the circumstances of different regions. If every region acts without shared national rules, common services and national coordination may be difficult.",
          "Federalism is one constitutional way to organise these responsibilities. It is not simply a promise that local offices will exist: regional governments have constitutionally recognised authority rather than only powers that the centre may freely withdraw."
        ]
      },
      {
        "heading": "2. Essential features of a federation",
        "paragraphs": [
          "A written or otherwise identifiable supreme constitution establishes more than one level of government and allocates powers between them. The allocation is protected by the constitutional framework, so neither level is merely an administrative branch of the other.",
          "Each level has institutions through which it exercises its responsibilities. A federation commonly has national institutions and regional institutions. The exact names, number of regions, and responsibilities differ from country to country; students should use the arrangement specified by the constitution being studied.",
          "A federation needs rules for interpreting the constitution and resolving disputes. Courts or other constitutionally established bodies may determine whether an institution has acted within its powers. Federal systems also need cooperation because responsibilities can overlap or depend on shared funding and planning.",
          "The existence of local councils alone does not make a country federal. In a unitary system, local authorities may be created and controlled by the centre. The key question is whether the constitution protects the authority of the component governments."
        ]
      },
      {
        "heading": "3. How powers are allocated",
        "paragraphs": [
          "A constitution may list subjects assigned to the national government, subjects assigned to regional governments, and subjects on which both levels may act. Some constitutions also state which rule prevails if valid laws conflict. Always read the relevant constitutional provisions instead of assuming that every federation uses the same list.",
          "A useful study method is to make a three-column table: national responsibilities, regional responsibilities, and shared or coordinated responsibilities. Add an example only after confirming that the constitution assigns it to that level.",
          "In Nigeria, the Constitution recognises federal, state, and local government structures. This lesson deliberately does not give a detailed list of current responsibilities: the relevant constitutional schedules and amendments must be checked directly before teaching or answering a question about a specific function."
        ]
      },
      {
        "heading": "4. Federal and unitary systems compared",
        "paragraphs": [
          "In a federal system, the constitution protects the powers of component governments. In a unitary system, the central authority has ultimate constitutional control and can generally alter the powers of subordinate local bodies through the applicable legal process.",
          "Both systems may provide services through local offices, and both may delegate responsibilities. Therefore, do not classify a system by counting administrative offices. Classify it by identifying where constitutional authority lies and whether regional powers are protected."
        ]
      },
      {
        "heading": "5. Possible advantages and challenges",
        "paragraphs": [
          "Federalism can allow decisions to reflect regional circumstances, create additional routes for political participation, and distribute public responsibilities across institutions. These are potential advantages, not guaranteed outcomes: they depend on the quality of institutions, resources, accountability, and cooperation.",
          "Coordination can be difficult when responsibilities overlap, when governments disagree about policy, or when funding does not match assigned duties. Different regional policies may also create uneven outcomes. Clear constitutional rules, public accountability, and sustained intergovernmental cooperation can help address these challenges."
        ]
      },
      {
        "heading": "6. Common misconceptions and examination advice",
        "paragraphs": [
          "Misconception: every country with local governments is a federation. Correction: ask whether component governments have constitutionally protected powers.",
          "Misconception: every federal country divides powers in the same way. Correction: the constitution of each federation determines its own allocation.",
          "Misconception: federalism always produces equal services across regions. Correction: outcomes depend on institutions, resources, and implementation.",
          "For a structured response, define the concept, explain the constitutional division of powers, describe two features, then discuss a benefit and a challenge. Support country-specific claims with the applicable constitution or verified syllabus."
        ]
      }
    ],
    "worked_examples": [
      {
        "title": "Classifying a system from its constitutional design",
        "prompt": "A country's constitution gives regional assemblies authority over specified subjects and protects that allocation. The central government cannot remove those powers by ordinary administrative direction. What feature does this demonstrate?",
        "steps": [
          "Identify the source of the regional authority: it is the constitution.",
          "Check whether the authority is protected rather than merely delegated by the centre.",
          "Connect constitutionally protected regional powers to the defining federal principle."
        ],
        "model_response": "This demonstrates a constitutional division of powers, a central feature of federalism. The regions exercise authority protected by the constitution rather than only powers delegated at the centre's discretion."
      },
      {
        "title": "Writing a balanced evaluation",
        "prompt": "Explain one possible benefit and one possible challenge of federalism.",
        "steps": [
          "State one benefit, such as decisions being more responsive to regional circumstances.",
          "Explain why that benefit may occur: regional institutions can focus on local needs within their constitutional responsibilities.",
          "State one challenge, such as disagreement over shared responsibilities.",
          "Explain why coordination rules and accountability matter."
        ],
        "model_response": "Federalism may make public decisions more responsive to regional circumstances because regional governments can address matters assigned to them by the constitution. However, governments may disagree where responsibilities overlap. Clear constitutional rules and cooperation are therefore important. Neither outcome is automatic; both depend on how institutions operate."
      }
    ],
    "summary": "Federalism constitutionally shares governing authority between national and regional governments. Its defining feature is protected constitutional allocation, not simply the presence of local offices. Constitutions differ, so verify each responsibility from the applicable source. Federalism can improve regional responsiveness and participation, but coordination and resource allocation can be challenging.",
    "key_points": [
      "Constitutionally protected powers distinguish federalism from simple administrative decentralisation.",
      "The constitution of each federation determines its own division of responsibilities.",
      "Local government offices alone do not prove that a system is federal.",
      "Potential benefits and challenges depend on institutional design and implementation.",
      "Verify Nigeria-specific responsibility lists against the current Constitution and applicable amendments."
    ],
    "practice": [
      {"question_type": "multiple_choice", "difficulty": "easy"},
      {"question_type": "multiple_choice", "difficulty": "intermediate"},
      {"question_type": "multiple_choice", "difficulty": "challenging"}
    ],
    "assignment": [
      {
        "title": "Compare federal and unitary government",
        "total_marks": 20,
        "suggested_minutes": 35,
        "instructions": "In 250–350 words, define federalism, explain two constitutional features, compare it with a unitary system, and discuss one possible advantage and one challenge. Use a country-specific constitutional example only when you can cite and verify its source."
      }
    ],
    "further_learning": [
      {"title": "JAMB Integrated Brochure and Syllabus System (subject-level syllabus review pending)", "url": "https://ibass.jamb.gov.ng/"},
      {"title": "NERDC curriculum information (the relevant curriculum document must be identified and reviewed)", "url": "https://nerdc.gov.ng/content_manager/curriculum.html"}
    ]
  }
  $content$::jsonb,
  'unavailable',
  'draft',
  'pending'
from public.idn_topics t
where t.title = 'Federalism'
  and t.section_label = 'Draft reference topic'
  and not exists (
    select 1 from public.idn_lessons l
    where l.topic_id = t.id and l.lesson_number = 1
  );

insert into public.idn_questions (
  lesson_id,
  question_type,
  difficulty,
  prompt,
  choices,
  explanation,
  marks,
  source_title,
  reuse_status,
  review_status
)
select
  l.id,
  q.question_type,
  q.difficulty,
  q.prompt,
  q.choices,
  q.explanation,
  1,
  'Original IDN Academy draft question',
  'original',
  'pending'
from public.idn_lessons l
cross join (values
  (
    'multiple_choice',
    'easy',
    'Which feature most clearly distinguishes a federation from simple administrative decentralisation?',
    '["Local offices exist in every region","Regional powers are allocated and protected by the constitution","The national government has a capital city","Public services are delivered by officials"]'::jsonb,
    'The defining feature is constitutionally protected authority for component governments, not merely the existence of local offices.',
    '{"choice_index":1}'::jsonb
  ),
  (
    'multiple_choice',
    'intermediate',
    'A student says that all federations assign the same responsibilities to regional governments. Which correction is best?',
    '["The responsibilities are determined by each federation''s constitution","Regional governments have no constitutional powers","Only courts assign responsibilities","Federal constitutions never describe government powers"]'::jsonb,
    'Federal constitutions differ. The allocation must be checked against the particular constitution being studied.',
    '{"choice_index":0}'::jsonb
  ),
  (
    'multiple_choice',
    'challenging',
    'A constitution assigns responsibilities to national and regional governments, but it is silent about resolving a dispute over a shared service. Which conclusion is most accurate?',
    '["The regional government automatically controls every shared matter","Federalism removes the need for cooperation","The system may need constitutional interpretation and intergovernmental coordination","The country must be unitary"]'::jsonb,
    'Shared or unclear responsibilities can require interpretation and coordination. The facts do not establish that either level automatically controls the matter.',
    '{"choice_index":2}'::jsonb
  )
) as q(question_type, difficulty, prompt, choices, explanation, answer_key)
where l.title = 'Federalism: meaning, features, and how it works'
  and l.lesson_number = 1
  and not exists (
    select 1 from public.idn_questions existing
    where existing.lesson_id = l.id and existing.prompt = q.prompt
  );

insert into idn_private.idn_question_keys (question_id, answer_key)
select q.id, seed.answer_key
from public.idn_questions q
join public.idn_lessons l on l.id = q.lesson_id
cross join (values
  (
    'Which feature most clearly distinguishes a federation from simple administrative decentralisation?',
    '{"choice_index":1}'::jsonb
  ),
  (
    'A student says that all federations assign the same responsibilities to regional governments. Which correction is best?',
    '{"choice_index":0}'::jsonb
  ),
  (
    'A constitution assigns responsibilities to national and regional governments, but it is silent about resolving a dispute over a shared service. Which conclusion is most accurate?',
    '{"choice_index":2}'::jsonb
  )
) as seed(prompt, answer_key)
where l.title = 'Federalism: meaning, features, and how it works'
  and l.lesson_number = 1
  and q.prompt = seed.prompt
on conflict (question_id) do nothing;

insert into public.idn_assignments (
  lesson_id,
  title,
  instructions,
  rubric,
  total_marks,
  suggested_minutes,
  model_answer,
  publication_status,
  review_status
)
select
  l.id,
  'Compare federal and unitary government',
  'In 250–350 words, define federalism, explain two constitutional features, compare it with a unitary system, and discuss one possible advantage and one challenge. Use a country-specific constitutional example only when you can cite and verify its source.',
  '[
    {"criterion":"Accurate definition and constitutional source of authority","marks":4},
    {"criterion":"Explanation of two federal features","marks":4},
    {"criterion":"Clear comparison with a unitary system","marks":4},
    {"criterion":"Reasoned advantage and challenge","marks":4},
    {"criterion":"Organisation, clarity, and verifiable supporting example","marks":4}
  ]'::jsonb,
  20,
  35,
  'A complete response should define federalism as constitutionally shared governing authority; explain protected powers and multiple levels of government; contrast this with the central constitutional authority of a unitary system; and evaluate one potential advantage and challenge without presenting either as inevitable. Country-specific examples require verified constitutional citations.',
  'draft',
  'pending'
from public.idn_lessons l
where l.title = 'Federalism: meaning, features, and how it works'
  and l.lesson_number = 1
  and not exists (
    select 1 from public.idn_assignments a
    where a.lesson_id = l.id and a.title = 'Compare federal and unitary government'
  );
