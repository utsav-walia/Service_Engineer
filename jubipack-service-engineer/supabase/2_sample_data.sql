-- =====================================================================
-- OPTIONAL sample data for a first test. Run after 1_schema.sql.
-- Creates one site, one machine, two parts, a test engineer and one job.
-- Test login on the phone:  mobile 9999999999   PIN 1234
-- Remove the test engineer before going live (see bottom of this file).
-- =====================================================================

insert into public.sites (name, company, city)
select 'Samsung Sriperumbudur', 'JUBI PACK', 'Sriperumbudur'
where not exists (select 1 from public.sites where name = 'Samsung Sriperumbudur');

insert into public.machines (machine_no, model, serial_no, site_id, warranty_end, last_hours,
                             plate_type, plate_mfg, plate_capacity, plate_voltage)
select 'JP-FL-0142', 'BYD EL30-Pro', '50201263077', s.id, date '2028-06-30', 2410,
       'EL30-Pro', '2026.06', '3000 kg', '80 V'
from public.sites s where s.name = 'Samsung Sriperumbudur'
on conflict (machine_no) do nothing;

select public.admin_add_engineer('Test Engineer', '9999999999', '1234');

select public.admin_create_job(
  'JP-FL-0142', '9999999999', 'Breakdown', 'Hydraulic leak, mast not lifting',
  '[{"part_no":"SAMPLE-SEAL-01","name":"Lift cylinder seal kit","qty":1,"billing":"warranty","issue_from":"Chennai store"},
    {"part_no":"SAMPLE-OIL-01","name":"Hydraulic oil (litre)","qty":4,"billing":"chargeable","issue_from":"Engineer van"}]'::jsonb
) as new_job_no;

-- ---------------------------------------------------------------------
-- Everyday commands for head office (until the dashboard is ready)
-- ---------------------------------------------------------------------
-- Add or reset an engineer (name, mobile, PIN):
--   select public.admin_add_engineer('Suresh K', '98xxxxxxxx', '4321');
--
-- Add a site and a machine:
--   insert into public.sites (name, company, city) values ('Client name', 'JUBI PACK', 'City');
--   insert into public.machines (machine_no, model, serial_no, site_id)
--   values ('JP-FL-0150', 'BYD ECB25', '<serial>', (select id from public.sites where name = 'Client name'));
--
-- Create a job with spares for an engineer:
--   select public.admin_create_job('JP-FL-0150', '98xxxxxxxx', 'Breakdown', 'Problem reported',
--     '[{"part_no":"<PART NO>","name":"<Part name>","qty":1,"billing":"chargeable","issue_from":"Chennai store"}]');
--
-- Remove the test engineer before going live:
--   update public.engineers set active = false where mobile = '9999999999';
