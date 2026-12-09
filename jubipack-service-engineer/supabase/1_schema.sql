-- =====================================================================
-- JUBI PACK Service — Supervisor / Engineer phone app
-- Supabase database setup. Run this whole file once in:
--   Supabase dashboard > SQL Editor > New query > paste > Run
-- Safe to run again: it only creates what is missing and replaces functions.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------
create table if not exists public.sites (
  id          bigint generated always as identity primary key,
  name        text not null,
  company     text default 'JUBI PACK',
  city        text,
  created_at  timestamptz not null default now()
);

create table if not exists public.machines (
  id              bigint generated always as identity primary key,
  machine_no      text not null unique,          -- e.g. JP-FL-0142 (printed on the QR sticker)
  model           text,                          -- e.g. BYD EL30-Pro
  serial_no       text,
  site_id         bigint references public.sites(id),
  warranty_end    date,
  last_hours      numeric,
  plate_type      text,
  plate_mfg       text,
  plate_capacity  text,
  plate_voltage   text,
  created_at      timestamptz not null default now()
);

create table if not exists public.engineers (
  id               bigint generated always as identity primary key,
  name             text not null,
  mobile           text not null unique,         -- 10 digits
  pin_hash         text not null,
  active           boolean not null default true,
  failed_attempts  int not null default 0,
  locked_until     timestamptz,
  created_at       timestamptz not null default now()
);

create table if not exists public.sessions (
  token        uuid primary key default gen_random_uuid(),
  engineer_id  bigint not null references public.engineers(id) on delete cascade,
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null default now() + interval '60 days'
);

create table if not exists public.parts (
  id          bigint generated always as identity primary key,
  part_no     text unique,
  name        text not null,
  unit        text not null default 'pc',
  price       numeric,
  created_at  timestamptz not null default now()
);

create sequence if not exists public.job_no_seq;

create table if not exists public.jobs (
  id               bigint generated always as identity primary key,
  job_no           text not null unique default
                   ('JC-' || to_char(now() at time zone 'Asia/Kolkata', 'YYMM') || '-' ||
                    lpad(nextval('public.job_no_seq')::text, 4, '0')),
  machine_id       bigint references public.machines(id),
  site_id          bigint references public.sites(id),
  engineer_id      bigint references public.engineers(id),
  complaint_type   text not null default 'Breakdown',
  problem          text,
  status           text not null default 'assigned'
                   check (status in ('assigned','in_progress','closed','cancelled')),
  due_date         date default (now() at time zone 'Asia/Kolkata')::date,
  assigned_at      timestamptz not null default now(),
  checkin_at       timestamptz,
  checkin_lat      double precision,
  checkin_lng      double precision,
  checkin_acc      double precision,
  hour_reading     numeric,
  diagnosis        text,
  work_done        text,
  plate_type       text,
  plate_serial     text,
  plate_mfg        text,
  plate_capacity   text,
  plate_voltage    text,
  customer_name    text,
  customer_mobile  text,
  signature_path   text,
  closed_at        timestamptz,
  created_at       timestamptz not null default now()
);

create table if not exists public.job_parts (
  id            bigint generated always as identity primary key,
  job_id        bigint not null references public.jobs(id) on delete cascade,
  part_id       bigint not null references public.parts(id),
  qty_assigned  numeric not null default 1 check (qty_assigned > 0),
  billing       text not null default 'chargeable' check (billing in ('warranty','chargeable')),
  issue_from    text,
  status        text not null default 'assigned'
                check (status in ('assigned','fitted','used_less','not_used')),
  qty_used      numeric,
  fitted_at     timestamptz,
  created_at    timestamptz not null default now()
);

create table if not exists public.upload_tickets (
  key          uuid primary key default gen_random_uuid(),
  job_id       bigint not null references public.jobs(id) on delete cascade,
  engineer_id  bigint not null references public.engineers(id),
  kind         text not null check (kind in ('machine','hour','plate','part','signature')),
  used         boolean not null default false,
  expires_at   timestamptz not null default now() + interval '30 minutes'
);

create table if not exists public.job_photos (
  id               bigint generated always as identity primary key,
  job_id           bigint not null references public.jobs(id) on delete cascade,
  kind             text not null check (kind in ('machine','hour','plate','part')),
  path             text not null,                -- file inside storage bucket "job-photos"
  device_taken_at  timestamptz,                  -- time on the phone when the photo was taken
  received_at      timestamptz not null default now(),  -- server time when it reached head office
  lat              double precision,
  lng              double precision,
  acc              double precision,
  engineer_id      bigint references public.engineers(id)
);

create table if not exists public.part_requests (
  id           bigint generated always as identity primary key,
  job_id       bigint not null references public.jobs(id) on delete cascade,
  engineer_id  bigint references public.engineers(id),
  part_text    text not null,
  qty          numeric not null default 1,
  note         text,
  status       text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at   timestamptz not null default now()
);

create table if not exists public.job_events (
  id           bigint generated always as identity primary key,
  job_id       bigint not null references public.jobs(id) on delete cascade,
  at           timestamptz not null default now(),
  text         text not null,
  engineer_id  bigint references public.engineers(id)
);

create index if not exists jobs_engineer_idx   on public.jobs(engineer_id, status);
create index if not exists job_parts_job_idx   on public.job_parts(job_id);
create index if not exists job_photos_job_idx  on public.job_photos(job_id);
create index if not exists job_events_job_idx  on public.job_events(job_id);

-- ---------------------------------------------------------------------
-- 2. Lock the tables. The phone app never reads tables directly; it only
--    calls the functions below, which check the engineer's login first.
-- ---------------------------------------------------------------------
alter table public.sites          enable row level security;
alter table public.machines       enable row level security;
alter table public.engineers      enable row level security;
alter table public.sessions       enable row level security;
alter table public.parts          enable row level security;
alter table public.jobs           enable row level security;
alter table public.job_parts      enable row level security;
alter table public.upload_tickets enable row level security;
alter table public.job_photos     enable row level security;
alter table public.part_requests  enable row level security;
alter table public.job_events     enable row level security;

revoke all on public.sites, public.machines, public.engineers, public.sessions, public.parts,
              public.jobs, public.job_parts, public.upload_tickets, public.job_photos,
              public.part_requests, public.job_events
  from anon, authenticated;

-- ---------------------------------------------------------------------
-- 3. Helpers (internal)
-- ---------------------------------------------------------------------
create or replace function public._norm_mobile(p text) returns text
language sql immutable as $$
  select right(regexp_replace(coalesce(p, ''), '\D', '', 'g'), 10)
$$;

create or replace function public._me(p_token uuid) returns bigint
language plpgsql security definer set search_path = public, extensions as $$
declare v bigint;
begin
  select s.engineer_id into v
    from sessions s join engineers e on e.id = s.engineer_id
   where s.token = p_token and s.expires_at > now() and e.active;
  if v is null then raise exception 'SESSION_EXPIRED'; end if;
  return v;
end $$;

-- returns the engineer id; raises if the job is not his (or closed, when p_open)
create or replace function public._my_job(p_token uuid, p_job bigint, p_open boolean default true)
returns bigint
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint; v_job jobs%rowtype;
begin
  v_me := _me(p_token);
  select * into v_job from jobs where id = p_job;
  if v_job.id is null or v_job.engineer_id is distinct from v_me then
    raise exception 'NOT_YOUR_JOB';
  end if;
  if p_open and v_job.status in ('closed','cancelled') then
    raise exception 'JOB_CLOSED';
  end if;
  return v_me;
end $$;

create or replace function public._job_json(p_job bigint) returns jsonb
language sql stable security definer set search_path = public, extensions as $$
  select jsonb_build_object(
    'job', to_jsonb(j),
    'site', to_jsonb(s),
    'machine', to_jsonb(m),
    'parts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', jp.id, 'part_no', p.part_no, 'name', p.name, 'unit', p.unit,
               'qty_assigned', jp.qty_assigned, 'billing', jp.billing,
               'issue_from', jp.issue_from, 'status', jp.status,
               'qty_used', jp.qty_used, 'fitted_at', jp.fitted_at) order by jp.id)
        from job_parts jp join parts p on p.id = jp.part_id
       where jp.job_id = j.id), '[]'::jsonb),
    'photos', coalesce((
      select jsonb_agg(jsonb_build_object('kind', ph.kind, 'received_at', ph.received_at,
                                          'device_taken_at', ph.device_taken_at) order by ph.id)
        from job_photos ph where ph.job_id = j.id), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object('at', ev.at, 'text', ev.text) order by ev.at, ev.id)
        from job_events ev where ev.job_id = j.id), '[]'::jsonb),
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object('part_text', r.part_text, 'qty', r.qty, 'note', r.note,
                                          'status', r.status, 'created_at', r.created_at) order by r.id)
        from part_requests r where r.job_id = j.id), '[]'::jsonb)
  )
  from jobs j
  left join sites s on s.id = j.site_id
  left join machines m on m.id = j.machine_id
  where j.id = p_job
$$;

-- ---------------------------------------------------------------------
-- 4. Functions the phone app calls
-- ---------------------------------------------------------------------
create or replace function public.server_now() returns timestamptz
language sql stable as $$ select now() $$;

create or replace function public.engineer_login(p_mobile text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare e engineers%rowtype; v_token uuid;
begin
  -- failures are returned (not raised) so the wrong-PIN counter is saved
  select * into e from engineers where mobile = _norm_mobile(p_mobile) and active;
  if e.id is null then return jsonb_build_object('error', 'LOGIN_FAILED'); end if;
  if e.locked_until is not null and e.locked_until > now() then
    return jsonb_build_object('error', 'LOCKED');
  end if;
  if e.pin_hash <> crypt(coalesce(p_pin, ''), e.pin_hash) then
    update engineers
       set failed_attempts = failed_attempts + 1,
           locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' end
     where id = e.id;
    return jsonb_build_object('error', 'LOGIN_FAILED');
  end if;
  update engineers set failed_attempts = 0, locked_until = null where id = e.id;
  delete from sessions where engineer_id = e.id and expires_at < now();
  insert into sessions(engineer_id) values (e.id) returning token into v_token;
  return jsonb_build_object('token', v_token, 'name', e.name, 'engineer_id', e.id, 'server_now', now());
end $$;

create or replace function public.engineer_logout(p_token uuid) returns void
language sql security definer set search_path = public as $$
  delete from sessions where token = p_token
$$;

create or replace function public.my_jobs(p_token uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint;
begin
  v_me := _me(p_token);
  return coalesce((
    select jsonb_agg(x order by x.sort_key, x.due_date, x.id)
      from (
        select j.id, j.job_no, j.status, j.complaint_type, j.problem, j.due_date,
               j.assigned_at, j.checkin_at, j.closed_at,
               s.name as site_name, m.machine_no, m.model,
               (select count(*) from job_parts jp where jp.job_id = j.id) as parts_total,
               (select count(*) from job_parts jp where jp.job_id = j.id and jp.status <> 'assigned') as parts_done,
               (select count(distinct kind) from job_photos ph where ph.job_id = j.id) as photo_kinds,
               case j.status when 'in_progress' then 0 when 'assigned' then 1 else 2 end as sort_key
          from jobs j
          left join sites s on s.id = j.site_id
          left join machines m on m.id = j.machine_id
         where j.engineer_id = v_me
           and j.status <> 'cancelled'
           and (j.status <> 'closed' or j.closed_at > now() - interval '7 days')
      ) x), '[]'::jsonb);
end $$;

create or replace function public.job_detail(p_token uuid, p_job bigint) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform _my_job(p_token, p_job, false);
  return _job_json(p_job);
end $$;

create or replace function public.job_checkin(p_token uuid, p_job bigint,
  p_lat double precision default null, p_lng double precision default null,
  p_acc double precision default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint; v_already timestamptz;
begin
  v_me := _my_job(p_token, p_job);
  select checkin_at into v_already from jobs where id = p_job;
  if v_already is null then
    update jobs set checkin_at = now(), status = 'in_progress',
                    checkin_lat = p_lat, checkin_lng = p_lng, checkin_acc = p_acc
     where id = p_job;
    insert into job_events(job_id, text, engineer_id)
    values (p_job, 'Checked in on site · ' ||
            case when p_lat is null then 'GPS not available'
                 else 'GPS ±' || round(coalesce(p_acc, 0))::text || ' m' end, v_me);
  end if;
  return _job_json(p_job);
end $$;

-- p_data keys (all optional): hour_reading, diagnosis, work_done,
-- plate_type, plate_serial, plate_mfg, plate_capacity, plate_voltage
create or replace function public.job_save(p_token uuid, p_job bigint, p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint; v_old numeric; v_new numeric;
begin
  v_me := _my_job(p_token, p_job);
  select hour_reading into v_old from jobs where id = p_job;
  if p_data ? 'hour_reading' then
    v_new := nullif(regexp_replace(coalesce(p_data->>'hour_reading', ''), '[^0-9.]', '', 'g'), '')::numeric;
  end if;
  update jobs set
    hour_reading   = case when p_data ? 'hour_reading'   then v_new else hour_reading end,
    diagnosis      = case when p_data ? 'diagnosis'      then p_data->>'diagnosis'      else diagnosis end,
    work_done      = case when p_data ? 'work_done'      then p_data->>'work_done'      else work_done end,
    plate_type     = case when p_data ? 'plate_type'     then p_data->>'plate_type'     else plate_type end,
    plate_serial   = case when p_data ? 'plate_serial'   then p_data->>'plate_serial'   else plate_serial end,
    plate_mfg      = case when p_data ? 'plate_mfg'      then p_data->>'plate_mfg'      else plate_mfg end,
    plate_capacity = case when p_data ? 'plate_capacity' then p_data->>'plate_capacity' else plate_capacity end,
    plate_voltage  = case when p_data ? 'plate_voltage'  then p_data->>'plate_voltage'  else plate_voltage end
  where id = p_job;
  if p_data ? 'hour_reading' and v_new is not null and v_new is distinct from v_old then
    insert into job_events(job_id, text, engineer_id)
    values (p_job, 'Hour meter ' ||
            case when v_new = trunc(v_new) then to_char(v_new, 'FM999,999,990')
                 else to_char(v_new, 'FM999,999,990.0') end || ' h', v_me);
  end if;
  return _job_json(p_job);
end $$;

-- p_status: fitted | used_less | not_used | assigned (undo)
create or replace function public.part_update(p_token uuid, p_job_part bigint,
  p_status text, p_qty_used numeric default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint; r record; v_qty numeric; v_txt text;
begin
  select jp.*, p.name as part_name into r
    from job_parts jp join parts p on p.id = jp.part_id where jp.id = p_job_part;
  if r.id is null then raise exception 'PART_NOT_FOUND'; end if;
  v_me := _my_job(p_token, r.job_id);
  if p_status = 'fitted' then
    v_qty := r.qty_assigned;
  elsif p_status = 'used_less' then
    if p_qty_used is null or p_qty_used <= 0 or p_qty_used >= r.qty_assigned then
      raise exception 'BAD_QTY';
    end if;
    v_qty := p_qty_used;
  elsif p_status = 'not_used' then
    v_qty := 0;
  elsif p_status = 'assigned' then
    v_qty := null;
  else
    raise exception 'BAD_STATUS';
  end if;
  update job_parts set status = p_status, qty_used = v_qty,
         fitted_at = case when p_status = 'assigned' then null else now() end
   where id = p_job_part;
  v_txt := case p_status
             when 'fitted'    then 'Fitted ' || r.part_name || ' × ' || v_qty::text
             when 'used_less' then 'Used ' || v_qty::text || ' of ' || r.qty_assigned::text || ' · ' || r.part_name
             when 'not_used'  then 'Not used · ' || r.part_name
             else 'Undo · ' || r.part_name end;
  insert into job_events(job_id, text, engineer_id) values (r.job_id, v_txt, v_me);
  return _job_json(r.job_id);
end $$;

create or replace function public.part_request(p_token uuid, p_job bigint, p_text text,
  p_qty numeric default 1, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint;
begin
  v_me := _my_job(p_token, p_job);
  if coalesce(trim(p_text), '') = '' then raise exception 'PART_TEXT_REQUIRED'; end if;
  insert into part_requests(job_id, engineer_id, part_text, qty, note)
  values (p_job, v_me, trim(p_text), coalesce(p_qty, 1), p_note);
  insert into job_events(job_id, text, engineer_id)
  values (p_job, 'Requested part from head office · ' || trim(p_text) || ' × ' || coalesce(p_qty, 1)::text, v_me);
  return _job_json(p_job);
end $$;

-- Gives the phone a one-time upload path for a photo or the signature.
create or replace function public.photo_ticket(p_token uuid, p_job bigint, p_kind text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint; v_key uuid;
begin
  v_me := _my_job(p_token, p_job);
  insert into upload_tickets(job_id, engineer_id, kind) values (p_job, v_me, p_kind)
  returning key into v_key;
  return jsonb_build_object('path',
    p_job::text || '/' || p_kind || '-' || v_key::text ||
    case when p_kind = 'signature' then '.png' else '.jpg' end);
end $$;

-- Used by the storage rule: a file may be uploaded only to a path from a live ticket.
create or replace function public.storage_upload_ok(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from upload_tickets t
     where p_name = t.job_id::text || '/' || t.kind || '-' || t.key::text ||
                    case when t.kind = 'signature' then '.png' else '.jpg' end
       and t.expires_at > now() and not t.used)
$$;

create or replace function public._use_ticket(p_job bigint, p_me bigint, p_kind text, p_path text)
returns void
language plpgsql security definer set search_path = public as $$
declare v_key uuid;
begin
  select key into v_key from upload_tickets t
   where t.job_id = p_job and t.engineer_id = p_me and t.kind = p_kind and not t.used
     and p_path = t.job_id::text || '/' || t.kind || '-' || t.key::text ||
                  case when t.kind = 'signature' then '.png' else '.jpg' end;
  if v_key is null then raise exception 'BAD_UPLOAD_PATH'; end if;
  update upload_tickets set used = true where key = v_key;
end $$;

create or replace function public.photo_add(p_token uuid, p_job bigint, p_kind text, p_path text,
  p_device_at timestamptz default null, p_lat double precision default null,
  p_lng double precision default null, p_acc double precision default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint;
begin
  v_me := _my_job(p_token, p_job);
  if p_kind not in ('machine','hour','plate','part') then raise exception 'BAD_KIND'; end if;
  perform _use_ticket(p_job, v_me, p_kind, p_path);
  insert into job_photos(job_id, kind, path, device_taken_at, lat, lng, acc, engineer_id)
  values (p_job, p_kind, p_path, p_device_at, p_lat, p_lng, p_acc, v_me);
  insert into job_events(job_id, text, engineer_id)
  values (p_job, 'Photo · ' || case p_kind when 'machine' then 'Machine' when 'hour' then 'Hour reading'
                                           when 'plate' then 'Number plate' else 'Spare part' end, v_me);
  return _job_json(p_job);
end $$;

-- p_data: customer_name, customer_mobile, work_done, signature_path
create or replace function public.job_close(p_token uuid, p_job bigint, p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_me bigint; j jobs%rowtype; v_missing text[] := '{}';
begin
  v_me := _my_job(p_token, p_job);
  select * into j from jobs where id = p_job;
  if j.checkin_at is null then v_missing := v_missing || 'check-in'::text; end if;
  if j.hour_reading is null then v_missing := v_missing || 'hour reading'::text; end if;
  if (select count(distinct kind) from job_photos where job_id = p_job) < 4 then
    v_missing := v_missing || 'all 4 photos'::text;
  end if;
  if exists (select 1 from job_parts where job_id = p_job and status = 'assigned') then
    v_missing := v_missing || 'confirm every spare part'::text;
  end if;
  if coalesce(trim(p_data->>'customer_name'), '') = '' then
    v_missing := v_missing || 'customer name'::text;
  end if;
  if coalesce(p_data->>'signature_path', '') = '' then
    v_missing := v_missing || 'customer signature'::text;
  end if;
  if array_length(v_missing, 1) > 0 then
    raise exception 'MISSING: %', array_to_string(v_missing, ', ');
  end if;
  perform _use_ticket(p_job, v_me, 'signature', p_data->>'signature_path');
  update jobs set status = 'closed', closed_at = now(),
         customer_name = trim(p_data->>'customer_name'),
         customer_mobile = _norm_mobile(p_data->>'customer_mobile'),
         work_done = coalesce(p_data->>'work_done', work_done),
         signature_path = p_data->>'signature_path'
   where id = p_job;
  update machines set last_hours = j.hour_reading,
         plate_type = coalesce(nullif(j.plate_type, ''), plate_type),
         serial_no = coalesce(nullif(j.plate_serial, ''), serial_no),
         plate_mfg = coalesce(nullif(j.plate_mfg, ''), plate_mfg),
         plate_capacity = coalesce(nullif(j.plate_capacity, ''), plate_capacity),
         plate_voltage = coalesce(nullif(j.plate_voltage, ''), plate_voltage)
   where id = j.machine_id;
  insert into job_events(job_id, text, engineer_id)
  values (p_job, 'Job closed · signed by ' || trim(p_data->>'customer_name'), v_me);
  return _job_json(p_job);
end $$;

-- Every new job gets its first timeline line.
create or replace function public._job_created() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into job_events(job_id, at, text) values (new.id, new.assigned_at, 'Job assigned by head office');
  return new;
end $$;
drop trigger if exists job_created on public.jobs;
create trigger job_created after insert on public.jobs
  for each row execute function public._job_created();

-- ---------------------------------------------------------------------
-- 5. Head-office helpers (run from the SQL Editor until the
--    Head Office Control dashboard is ready). Not callable from the phone.
-- ---------------------------------------------------------------------
create or replace function public.admin_add_engineer(p_name text, p_mobile text, p_pin text)
returns bigint
language plpgsql security definer set search_path = public, extensions as $$
declare v_id bigint;
begin
  if length(coalesce(p_pin, '')) < 4 then raise exception 'PIN must be at least 4 digits'; end if;
  insert into engineers(name, mobile, pin_hash)
  values (p_name, _norm_mobile(p_mobile), crypt(p_pin, gen_salt('bf')))
  on conflict (mobile) do update
    set name = excluded.name, pin_hash = excluded.pin_hash, active = true,
        failed_attempts = 0, locked_until = null
  returning id into v_id;
  return v_id;
end $$;

-- p_parts example:
-- '[{"part_no":"SEAL-KIT-01","name":"Lift cylinder seal kit","qty":1,"billing":"warranty","issue_from":"Chennai store"}]'
create or replace function public.admin_create_job(p_machine_no text, p_engineer_mobile text,
  p_complaint text default 'Breakdown', p_problem text default null,
  p_parts jsonb default '[]'::jsonb) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare m machines%rowtype; v_eng bigint; v_job bigint; v_no text; x jsonb; v_part bigint;
begin
  select * into m from machines where machine_no = p_machine_no;
  if m.id is null then raise exception 'Machine % not found', p_machine_no; end if;
  select id into v_eng from engineers where mobile = _norm_mobile(p_engineer_mobile) and active;
  if v_eng is null then raise exception 'Engineer % not found', p_engineer_mobile; end if;
  insert into jobs(machine_id, site_id, engineer_id, complaint_type, problem)
  values (m.id, m.site_id, v_eng, coalesce(p_complaint, 'Breakdown'), p_problem)
  returning id, job_no into v_job, v_no;
  for x in select * from jsonb_array_elements(coalesce(p_parts, '[]'::jsonb)) loop
    select id into v_part from parts
     where (x->>'part_no' is not null and part_no = x->>'part_no')
        or (x->>'part_no' is null and name = x->>'name')
     limit 1;
    if v_part is null then
      insert into parts(part_no, name) values (x->>'part_no', coalesce(x->>'name', x->>'part_no'))
      returning id into v_part;
    end if;
    insert into job_parts(job_id, part_id, qty_assigned, billing, issue_from)
    values (v_job, v_part, coalesce((x->>'qty')::numeric, 1),
            coalesce(x->>'billing', 'chargeable'), x->>'issue_from');
  end loop;
  return v_no;
end $$;

-- ---------------------------------------------------------------------
-- 6. Who may call what
-- ---------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon, authenticated;

grant execute on function
  public.server_now(),
  public.engineer_login(text, text),
  public.engineer_logout(uuid),
  public.my_jobs(uuid),
  public.job_detail(uuid, bigint),
  public.job_checkin(uuid, bigint, double precision, double precision, double precision),
  public.job_save(uuid, bigint, jsonb),
  public.part_update(uuid, bigint, text, numeric),
  public.part_request(uuid, bigint, text, numeric, text),
  public.photo_ticket(uuid, bigint, text),
  public.photo_add(uuid, bigint, text, text, timestamptz, double precision, double precision, double precision),
  public.job_close(uuid, bigint, jsonb),
  public.storage_upload_ok(text)
to anon, authenticated;

-- ---------------------------------------------------------------------
-- 7. Photo storage: private bucket, uploads only with a ticket
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('job-photos', 'job-photos', false, 5242880, array['image/jpeg', 'image/png'])
on conflict (id) do nothing;

drop policy if exists "phone app uploads with ticket" on storage.objects;
create policy "phone app uploads with ticket" on storage.objects
  for insert to anon, authenticated
  with check (bucket_id = 'job-photos' and public.storage_upload_ok(name));
