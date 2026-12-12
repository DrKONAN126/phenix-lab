-- PHÉNIX LAB shared database (Supabase/Postgres)
-- Run once in the Supabase SQL Editor. No patient records are included here.

create table if not exists public.cabinet_members (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text not null default '',
  role text not null default 'pending'
    check (role in ('pending', 'admin', 'responsable', 'secretaire', 'comptable')),
  active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.cabinet_records (
  category text not null,
  record_id text not null,
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null,
  primary key (category, record_id)
);

create unique index if not exists cabinet_patient_code_uq
  on public.cabinet_records ((payload->>'code')) where category = 'patients';
create unique index if not exists cabinet_order_number_uq
  on public.cabinet_records ((payload->>'number')) where category = 'orders';
create unique index if not exists cabinet_invoice_number_uq
  on public.cabinet_records ((payload->>'number')) where category = 'invoices';
create unique index if not exists cabinet_rework_code_uq
  on public.cabinet_records ((payload->>'code')) where category = 'reworks';

alter table public.cabinet_members enable row level security;
alter table public.cabinet_records enable row level security;

create or replace function public.cabinet_role()
returns text
language sql stable security definer
set search_path = public
as $$
  select role from public.cabinet_members
  where id = auth.uid() and active = true
  limit 1
$$;

create or replace function public.cabinet_can_read(p_category text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select case public.cabinet_role()
    when 'admin' then true
    when 'responsable' then p_category in ('patients','dentists','labs','orders','history','reworks','attachments','invoices','payments','credits','expenses','settings','perms','importBatches','externalRecords')
    when 'secretaire' then p_category in ('patients','dentists','labs','orders','history','reworks','attachments','settings','perms','importBatches','externalRecords')
    when 'comptable' then p_category in ('patients','dentists','labs','orders','history','reworks','invoices','payments','credits','expenses','settings','perms')
    else false
  end
$$;

create or replace function public.cabinet_can_write(p_category text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select case public.cabinet_role()
    when 'admin' then true
    when 'responsable' then p_category in ('patients','orders','history','reworks','attachments','importBatches','externalRecords')
    when 'secretaire' then p_category in ('patients','orders','history','reworks','attachments','importBatches','externalRecords')
    when 'comptable' then p_category in ('invoices','payments','credits','expenses')
    else false
  end
$$;

drop policy if exists "cabinet members read own or admin" on public.cabinet_members;
create policy "cabinet members read own or admin"
  on public.cabinet_members for select to authenticated
  using (id = auth.uid() or public.cabinet_role() = 'admin');

drop policy if exists "admin updates cabinet members" on public.cabinet_members;
create policy "admin updates cabinet members"
  on public.cabinet_members for update to authenticated
  using (public.cabinet_role() = 'admin')
  with check (public.cabinet_role() = 'admin');

drop policy if exists "members read permitted records" on public.cabinet_records;
create policy "members read permitted records"
  on public.cabinet_records for select to authenticated
  using (public.cabinet_can_read(category));

drop policy if exists "members insert permitted records" on public.cabinet_records;
create policy "members insert permitted records"
  on public.cabinet_records for insert to authenticated
  with check (public.cabinet_can_write(category) or (category = 'audit' and public.cabinet_role() is not null));

drop policy if exists "members update permitted records" on public.cabinet_records;
create policy "members update permitted records"
  on public.cabinet_records for update to authenticated
  using (public.cabinet_can_write(category))
  with check (public.cabinet_can_write(category));

drop policy if exists "members delete permitted records" on public.cabinet_records;
create policy "members delete permitted records"
  on public.cabinet_records for delete to authenticated
  using (public.cabinet_can_write(category));

grant select, update on public.cabinet_members to authenticated;
grant select, insert, update, delete on public.cabinet_records to authenticated;

create or replace function public.cabinet_has_admin()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists(select 1 from public.cabinet_members where role = 'admin' and active = true)
$$;
revoke all on function public.cabinet_has_admin() from public;
grant execute on function public.cabinet_has_admin() to anon, authenticated;

-- Promote the intended owner account manually in SQL Editor after sign-up.
-- Never let the first public signup claim administrator privileges.
drop function if exists public.cabinet_bootstrap_first_admin(text);

create or replace function public.cabinet_handle_new_auth_user()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.cabinet_members(id, email, full_name, role, active)
  values (new.id, coalesce(new.email, ''), coalesce(new.raw_user_meta_data->>'full_name', ''), 'pending', false)
  on conflict (id) do update
    set email = excluded.email,
        full_name = coalesce(nullif(excluded.full_name, ''), public.cabinet_members.full_name),
        updated_at = now();
  return new;
end
$$;

drop trigger if exists on_auth_user_created_phx on auth.users;
create trigger on_auth_user_created_phx
  after insert on auth.users
  for each row execute function public.cabinet_handle_new_auth_user();

create or replace function public.cabinet_touch_record()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at = now();
  new.updated_by = auth.uid();
  return new;
end $$;
drop trigger if exists cabinet_records_updated_at on public.cabinet_records;
create trigger cabinet_records_updated_at
  before insert or update on public.cabinet_records
  for each row execute function public.cabinet_touch_record();

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('phenix-attachments', 'phenix-attachments', false, 1048576,
        array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 1048576,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "cabinet members read attachments" on storage.objects;
create policy "cabinet members read attachments"
  on storage.objects for select to authenticated
  using (bucket_id = 'phenix-attachments' and public.cabinet_can_read('attachments'));

drop policy if exists "authorized members add attachments" on storage.objects;
create policy "authorized members add attachments"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'phenix-attachments' and public.cabinet_can_write('attachments'));

drop policy if exists "authorized members update attachments" on storage.objects;
create policy "authorized members update attachments"
  on storage.objects for update to authenticated
  using (bucket_id = 'phenix-attachments' and public.cabinet_can_write('attachments'))
  with check (bucket_id = 'phenix-attachments' and public.cabinet_can_write('attachments'));

drop policy if exists "authorized members delete attachments" on storage.objects;
create policy "authorized members delete attachments"
  on storage.objects for delete to authenticated
  using (bucket_id = 'phenix-attachments' and public.cabinet_can_write('attachments'));

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'cabinet_records'
  ) then
    execute 'alter publication supabase_realtime add table public.cabinet_records';
  end if;
end $$;

