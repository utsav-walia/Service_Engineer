# JUBI PACK Service — Supervisor / Engineer Phone App

A phone app (installable to the home screen) for onsite engineers:
My jobs → Scan machine QR → Check in (time + GPS) → Confirm spares assigned by head office
→ 4 required photos (Machine, Hour reading, Number plate, Spare part) stamped with date, time, GPS
→ Customer signature → Close job → WhatsApp report to customer.

Everything works **without signal**: changes and photos are saved on the phone and upload
automatically, in order, when the phone is back online.

## Files

| File | What it is |
|---|---|
| `index.html` | The whole app |
| `config.js` | Your Supabase address and key (empty = demo mode) |
| `manifest.webmanifest`, `sw.js`, `img/` | Home-screen install, app icon, offline support |
| `supabase/1_schema.sql` | Database setup — run once |
| `supabase/2_sample_data.sql` | Optional test data + everyday head-office commands |

## Try it first (demo mode)

Leave `config.js` empty and open the app. Log in with mobile **9999999999**, PIN **1234**.
Demo data stays only on that phone.

## Go live — step by step

1. **Create the database** — supabase.com → New project → name `jubipack-service`, region **Mumbai (ap-south-1)**.
   Use a **new project** (not the HR ERP one): the setup locks all tables in its project.
2. **Run the setup** — Supabase → SQL Editor → New query → paste all of `supabase/1_schema.sql` → Run.
   Then (optional) run `supabase/2_sample_data.sql` for a test job.
3. **Connect the app** — Supabase → Project Settings → API. Copy the Project URL and the
   **anon public** (or **publishable**) key into `config.js`. Never use the service_role / secret key.
4. **Put it online** — Netlify → Add new site → Deploy manually → drag the whole folder.
   Suggested name: `jubipack-service` → `https://jubipack-service.netlify.app`.
5. **Add engineers** — in the SQL Editor:
   `select public.admin_add_engineer('Suresh K', '98xxxxxxxx', '4321');`
6. **Add sites and machines** (see the commented examples at the bottom of `2_sample_data.sql`),
   and print a QR sticker for each machine with just its machine number, e.g. `JP-FL-0142`.
7. **Create jobs with spares** until the Head Office Control dashboard is ready:
   `select public.admin_create_job('JP-FL-0142', '98xxxxxxxx', 'Breakdown', 'Problem', '[{"part_no":"…","name":"…","qty":1,"billing":"warranty","issue_from":"Chennai store"}]');`
8. **Install on each phone** — open the link in Chrome → menu ⋮ → **Add to Home screen**
   (iPhone: Safari → Share → Add to Home Screen). Allow **camera** and **location** when asked.
9. **Pilot** — one engineer, one site, a few days. Then remove the test engineer:
   `update public.engineers set active = false where mobile = '9999999999';`

## Rules built in

- Engineer sees only his own jobs. Login = mobile + PIN; 5 wrong PINs lock it for 15 minutes.
- Tables cannot be read or changed from outside — only through the app's checked functions.
- Photos go to a **private** storage bucket `job-photos`; an upload is accepted only with a
  one-time ticket from the app, so random uploads are blocked.
- Times on the record come from the server, not the phone clock. Each photo also keeps the
  time the phone took it and its GPS.
- Photos older than 5 minutes are rejected (stops picking old gallery photos on most phones).
- A job cannot close until: checked in, hour reading entered, all 4 photos, every assigned
  spare confirmed (Fitted / Used less / Not used), customer name and signature.
- Extra parts can only be **requested**; head office approves them.
- Closing updates the machine's last hour reading and plate details.

## Viewing photos (until the dashboard is ready)

Supabase → Storage → `job-photos` → folder = job id. Each job's records are in
Table Editor → `jobs`, `job_parts`, `job_photos`, `job_events`, `part_requests`.
