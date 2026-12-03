-- WU Mathe: authenticated learner / teacher progress.
-- Run once in Supabase SQL Editor. Create users in Authentication after this.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  role text not null default 'student' check (role in ('student','teacher')),
  created_at timestamptz not null default now()
);

create or replace function public.bootstrap_profile()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles(user_id, display_name, role)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'display_name',''), split_part(new.email,'@',1)),
    'student'
  ) on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_wu_math on auth.users;
create trigger on_auth_user_created_wu_math
after insert on auth.users
for each row execute procedure public.bootstrap_profile();

create or replace function public.is_wu_teacher()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where user_id = auth.uid() and role = 'teacher'
  );
$$;

create table if not exists public.practice_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  topic_id text not null,
  task_id text not null,
  task_text text not null,
  selected_answer text,
  correct boolean not null,
  hint_used boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists practice_attempts_user_time
  on public.practice_attempts(user_id, created_at desc);

create table if not exists public.task_completions (
  user_id uuid not null references auth.users(id) on delete cascade,
  topic_id text not null,
  task_id text not null,
  completed_at timestamptz not null default now(),
  primary key(user_id, task_id)
);

create table if not exists public.vocabulary_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  topic_id text not null,
  term_id text not null,
  known boolean not null,
  created_at timestamptz not null default now()
);
create index if not exists vocabulary_attempts_user_time
  on public.vocabulary_attempts(user_id, created_at desc);

alter table public.profiles enable row level security;
alter table public.practice_attempts enable row level security;
alter table public.task_completions enable row level security;
alter table public.vocabulary_attempts enable row level security;

drop policy if exists "profiles self or teacher read" on public.profiles;
create policy "profiles self or teacher read" on public.profiles
for select to authenticated using (user_id = auth.uid() or public.is_wu_teacher());

drop policy if exists "profile self name update" on public.profiles;
create policy "profile self name update" on public.profiles
for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke update on public.profiles from authenticated;
grant update(display_name) on public.profiles to authenticated;

drop policy if exists "learner writes own attempts" on public.practice_attempts;
create policy "learner writes own attempts" on public.practice_attempts
for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "learner or teacher reads attempts" on public.practice_attempts;
create policy "learner or teacher reads attempts" on public.practice_attempts
for select to authenticated using (user_id = auth.uid() or public.is_wu_teacher());

drop policy if exists "learner manages own completions" on public.task_completions;
drop policy if exists "learner reads own completions" on public.task_completions;
create policy "learner or teacher reads completions" on public.task_completions
for select to authenticated using (user_id = auth.uid() or public.is_wu_teacher());
create policy "learner inserts own completions" on public.task_completions
for insert to authenticated with check (user_id = auth.uid());
create policy "learner deletes own completions" on public.task_completions
for delete to authenticated using (user_id = auth.uid());

drop policy if exists "learner writes own vocabulary" on public.vocabulary_attempts;
create policy "learner writes own vocabulary" on public.vocabulary_attempts
for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "learner or teacher reads vocabulary" on public.vocabulary_attempts;
create policy "learner or teacher reads vocabulary" on public.vocabulary_attempts
for select to authenticated using (user_id = auth.uid() or public.is_wu_teacher());

grant usage on schema public to authenticated;
grant select on public.profiles to authenticated;
grant update(display_name) on public.profiles to authenticated;
grant select, insert on public.practice_attempts to authenticated;
grant select, insert, delete on public.task_completions to authenticated;
grant select, insert on public.vocabulary_attempts to authenticated;


create table if not exists public.legacy_snapshots (
  user_id uuid not null references auth.users(id) on delete cascade,
  storage_key text not null,
  state jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key(user_id, storage_key)
);

alter table public.legacy_snapshots enable row level security;
drop policy if exists "learner reads own legacy snapshots" on public.legacy_snapshots;
create policy "learner or teacher reads legacy snapshots" on public.legacy_snapshots
for select to authenticated using (user_id = auth.uid() or public.is_wu_teacher());
drop policy if exists "learner writes own legacy snapshots" on public.legacy_snapshots;
create policy "learner writes own legacy snapshots" on public.legacy_snapshots
for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "learner updates own legacy snapshots" on public.legacy_snapshots;
create policy "learner updates own legacy snapshots" on public.legacy_snapshots
for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update on public.legacy_snapshots to authenticated;

-- After creating both users in Supabase Authentication, assign the teacher role:
-- update public.profiles p
-- set role='teacher', display_name='Анастасия'
-- from auth.users u
-- where p.user_id=u.id and lower(u.email)=lower('TEACHER_EMAIL');
-- Keep the student as role='student'; do not add public sign-up.
