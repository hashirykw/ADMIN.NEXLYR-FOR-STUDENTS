# YourExaminer · Admin panel and backend

Two things live in this repo:

1. **The panel** (`index.html` + `assets/`) for `admin.yourexaminer.com`. Only admins sign in here, with a password and an authenticator code.
2. **The whole backend** (`supabase/`): database tables, security rules, storage buckets and the server functions. The student site (`NEXLYR-FOR-STUDENTS`) talks to the same Supabase project.

Static files, no build step. With no Supabase keys in `assets/js/config.js` the panel runs in **preview mode** with sample data. On the sign-in page, press Admin to look around.

---

## How it works

| Flow | What happens |
|---|---|
| Student signs up | `register` function creates the login immediately (Free plan works straight away). A paid plan sends the slip with the form. |
| Payment slip | Lands in **Payment slips** (bell + count in the menu). The slip opens in the panel. **Approve** starts or extends the plan and notifies the student. **Reject** asks for a reason the student sees. |
| Assignments | **Assignments → Set work**, for everyone, one level or one student. It lands in the student's portal and on the parent's page. Students hand in text or photos, you mark it there. |
| Parents | **Parents** lists every parent, their children and their WhatsApp number. |
| Mock exam | Date, fee and open or closed are set on **Mock exam** and read by the website straight away. |
| AI checking | `ai-check` reserves the check and counts the quota in one locked step. Short typed answers (≤ 6 marks) go to the light model; essays and photos go to Sonnet. The report comes back in the Cambridge examiner-report format. Your corrections are fed back as calibration for that subject. |
| Cost control | A monthly AI budget pauses the checker by itself. **AI settings** has a pause switch with the message students see. Failed checks never count. |
| Notes | Public notes are in the public `notes` bucket. Members-only notes are in the private `members-notes` bucket and open only for paid plans. |

### Plans (editable in **Plans**)

Student plans only. The old teacher plan is switched off and goes with migration 019; its row is kept in `supabase/archive/teacher_features.sql`. Prices, limits and features are read from the `plans` table by the website and the sign-up. Enter the real per-token prices in **Marking settings** so the cost figures are exact.

---

## Setting it up (once)

1. **Create the Supabase project** in the new account. Note the project URL and the **publishable** key (Settings → API).
2. **Run the database files**: in the SQL editor, run these in order:
   `supabase/migrations/20261120000001_core.sql` → `…02_security.sql` → `…03_seed.sql` → `…04_grants.sql`
   Or, with the Supabase CLI linked to the project, run `supabase db push`.
3. **Auth settings** (Authentication → URL configuration):
   Site URL `https://yourexaminer.com`. Add the redirect URL `https://yourexaminer.com/portal`.
4. **Deploy the functions** (CLI, from this repo):
   ```
   supabase functions deploy register payment admin ai-check
   ```
   `supabase/config.toml` already turns off the gateway JWT check: every function checks the caller itself.
5. **Secrets**:
   ```
   supabase secrets set ANTHROPIC_API_KEY=sk-ant-…            # leave out until you're ready: checks return labelled preview reports
   supabase secrets set ALLOWED_ORIGINS=https://yourexaminer.com,https://admin.yourexaminer.com
   supabase secrets set IP_SALT=<any long random text>
   ```
6. **Keys in both sites**: paste the URL and publishable key into `assets/js/config.js` here and in `NEXLYR-FOR-STUDENTS`.
7. **Make yourself admin**: sign up on the student site with `nexlyr.solutions@gmail.com`, then run this in the SQL editor:
   ```sql
   select public.set_role(id, 'admin') from auth.users where email = 'nexlyr.solutions@gmail.com';
   ```
   After that, add other admins from **Settings → Admins**.
8. **Payment accounts**: Settings → Payment accounts. Until you add them, students see "Account details coming soon" and a WhatsApp button.
9. **Vercel**: one project per repo. `NEXLYR-FOR-STUDENTS` → `yourexaminer.com`, this repo → `admin.yourexaminer.com`.

---

## Files

```
index.html                 the panel (sign-in + shell)
assets/css/                tokens.css · base.css (shared with the student site) · ink.css · dock.css · dash.css · report.css (shared with the website) · panel.css (only this panel)
assets/js/config.js        Supabase URL + publishable key
assets/js/admin-core.js    helpers, modal, preview data
assets/js/admin-views.js   admin pages: slips, leads, visitors, mock exam, students, papers, notes, plans, subjects, marking settings, settings
assets/js/admin-home.js    overview
assets/js/admin-work.js    assignments and parents
assets/js/admin-app.js     sign-in, menu, router, notification bell
assets/js/report.js        examiner report renderer (same file as the student site)
supabase/migrations/       001 tables · 002 security, storage and every RPC · 003 plans, subjects, settings · 004 Data API access
supabase/functions/        register · payment · admin · ai-check (+ _shared/util.ts)
```

## Security notes
- The browser only ever has the publishable key. Row-level security is on for every table.
- Logins, money and AI results are only written by the functions, using the service role, or by `SECURITY DEFINER` functions that check the caller.
- Students can't change their own role or plan. `profiles` has no update policy for them; they use `update_my_profile()`, which only touches name, phone, country, level and school.
- Slips are in a private bucket that only admins can read. Answer photos can be read by the student and admins.
- The Anthropic key is only a function secret. It is never in the database, this panel or the student site.
- The student's answer goes to the model marked as data, with an instruction to ignore anything inside it that asks for marks.

Designed and built by Nexlyr Solutions.

## Live backend (22 December 2026)

- Supabase project `nexlyr-for-students` (ref `iwqponrkelgqhhtzykpy`, Paris, moved here on 1 January 2027). All the files in `supabase/migrations` are applied, in order. Accounts made before the move are not in it.
- Edge functions: `account` (register, payment), `api` (admin, ai-check, verify), `free` (visitor checker) and `mail-test` (the "Send a test email" button in Settings). Deploy one with `supabase functions deploy <name> --no-verify-jwt`.
- **First admin login:** Supabase dashboard, Authentication, Users, Add user, with nexlyr.solutions@gmail.com and "Auto confirm user" on. It becomes an admin by itself (see `admin_invites` in 005).
- **AI marking:** add `ANTHROPIC_API_KEY` under Edge Functions, Secrets. Until then reports are labelled as demos and nothing is counted.
- Leads from the public demo form land in the panel under Leads.
- Teachers, classes, lectures, registers, class tests and teacher invoices leave the database with migration 019, which is written and tested but waits for the owner's approval in Supabase (nine empty tables, 24 functions, the old plan). Their full structure is in `supabase/archive/teacher_features.sql` for when they come back: run parts 1 and 2, then use parts 3 and 4 as the guide for the shared functions. The `api` function that is live now still holds three unused teacher actions (admins only, they answer with an error); they go with its next deploy.

## Dashboards
- `supabase/migrations/20261222000007_progress.sql` stores watch time and builds the numbers behind the graphs (`my_stats`, `child_stats`). It is already applied to the live database.
- The look is shared with the student site: same colours, fonts, buttons, menu, light and dark button and sound button. Edit those files there, then run `sh scripts/sync-look.sh ../nexlyr-for-students` here.

## Paper checker (January 2027)
1. Run `supabase/migrations/20270101000011_paper_checker.sql` in the SQL editor. Papers now land under **Papers** and are marked by hand.
2. To mark automatically: `supabase functions deploy api --no-verify-jwt`, save `ANTHROPIC_API_KEY` in Edge Functions, Secrets, then switch on "Mark papers automatically" in Marking settings. The every-minute job (`supabase/setup/when-marking-goes-live.sql`) is already running and waits for that switch.
- Depth 1-40 uses the light model straight away. 41-100 uses the main model in a batch. A batch slower than 12 minutes is stopped and marked directly. After 30 minutes or 3 tries the paper goes back uncounted.
- Private spending limits per student (`plans.cap_pkr`): Rs 600 on Student, Rs 1,400 on Pro. Past it only Quick works. AI cost of failed tries is recorded.

## Admin login and emails (1 January 2027)
- A login added in Supabase, Authentication, Users with an address in `admin_invites` becomes an admin by itself (migration 016 fixed this).
- Admins type a 6-digit code from an authenticator app after the password. The first sign-in shows the QR code. Without the code the database and the functions refuse every admin action.
- New phone or lost app: Supabase, Authentication, Users, open the user, remove the MFA factor. The next sign-in shows a new QR code.
- Emails need `GMAIL_USER` and `GMAIL_APP_PASSWORD` (or `RESEND_API_KEY`) under Edge Functions, Secrets. New students and parents get "We've received your registration"; admins get a bell notice with the phone number.
- Functions: `account` = sign-up and payment slips, `api` = admin, ai-check, verify, `free` = the free checker. Deploy each with `--no-verify-jwt`.
- **2 devices per student** (migration 017): `claim_place()` runs after each sign-in, `sign_ins` keeps the device, IP and time, and a third device is refused. Students, Manage in the panel shows them. Unused for 7 days = freed.
