-- Smart School — Live Backend Tables (Supabase SQL Editor me pura paste karke Run karo)
-- Ye script dobara run karna safe hai (idempotent).

create extension if not exists pgcrypto;

create table if not exists public.ss_schools (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  principal_name text default '',
  mobile text default '',
  from_class int not null default 6,
  to_class int not null default 10,
  sections text[] not null default array['A','B'],
  mediums text[] not null default array['Hindi','English'],
  created_at timestamptz default now()
);

create table if not exists public.ss_teachers (
  id uuid primary key default gen_random_uuid(),
  school_id uuid references public.ss_schools(id) on delete set null,
  name text not null,
  mobile text default '',
  subjects text[] default '{}',
  medium text default 'Both',
  classes text[] default '{}',
  status text default 'pending',
  created_at timestamptz default now()
);

create table if not exists public.ss_students (
  id uuid primary key default gen_random_uuid(),
  school_id uuid references public.ss_schools(id) on delete set null,
  name text not null,
  classroom text default '',
  roll int default 0,
  fees_paid boolean default false,
  att_pct int default 100,
  created_at timestamptz default now()
);

create table if not exists public.ss_attendance (
  id uuid primary key default gen_random_uuid(),
  school_id uuid references public.ss_schools(id) on delete set null,
  classroom text not null,
  student_name text not null,
  status text not null default 'Present',
  att_date date default current_date,
  marked_by text default '',
  created_at timestamptz default now()
);

create table if not exists public.ss_notices (
  id uuid primary key default gen_random_uuid(),
  school_id uuid references public.ss_schools(id) on delete set null,
  type text default 'general',
  title text not null,
  msg text default '',
  lang text default 'Hinglish',
  from_role text default 'Principal',
  created_at timestamptz default now()
);

create table if not exists public.ss_homework (
  id uuid primary key default gen_random_uuid(),
  school_id uuid references public.ss_schools(id) on delete set null,
  classroom text not null,
  subject text default '',
  text text not null,
  created_at timestamptz default now()
);

-- RLS on karo, demo ke liye sabko read/write allow
-- (Asli launch se pehle proper login-based policies lagani hain.)
alter table public.ss_schools enable row level security;
alter table public.ss_teachers enable row level security;
alter table public.ss_students enable row level security;
alter table public.ss_attendance enable row level security;
alter table public.ss_notices enable row level security;
alter table public.ss_homework enable row level security;

drop policy if exists "ss_schools_all" on public.ss_schools;
create policy "ss_schools_all" on public.ss_schools for all using (true) with check (true);
drop policy if exists "ss_teachers_all" on public.ss_teachers;
create policy "ss_teachers_all" on public.ss_teachers for all using (true) with check (true);
drop policy if exists "ss_students_all" on public.ss_students;
create policy "ss_students_all" on public.ss_students for all using (true) with check (true);
drop policy if exists "ss_attendance_all" on public.ss_attendance;
create policy "ss_attendance_all" on public.ss_attendance for all using (true) with check (true);
drop policy if exists "ss_notices_all" on public.ss_notices;
create policy "ss_notices_all" on public.ss_notices for all using (true) with check (true);
drop policy if exists "ss_homework_all" on public.ss_homework;
create policy "ss_homework_all" on public.ss_homework for all using (true) with check (true);

-- Permission (ye zaroori hai warna app ko "permission denied" aayega)
grant select, insert, update, delete on public.ss_schools to anon, authenticated;
grant select, insert, update, delete on public.ss_teachers to anon, authenticated;
grant select, insert, update, delete on public.ss_students to anon, authenticated;
grant select, insert, update, delete on public.ss_attendance to anon, authenticated;
grant select, insert, update, delete on public.ss_notices to anon, authenticated;
grant select, insert, update, delete on public.ss_homework to anon, authenticated;
