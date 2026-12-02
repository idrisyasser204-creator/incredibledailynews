# Incredible Daily News (IDN)

A responsive newsroom and learning-platform development preview. Public news remains readable without an account or payment.

## Run locally

Serve the project over HTTP (rather than opening the HTML file directly):

```sh
python3 -m http.server 4173
```

Then open `http://localhost:4173`. The Supabase JavaScript client, editorial images, and web fonts load from external providers when a network connection is available.

## Supabase setup

Account services are optional and disabled until configured. This prototype uses Supabase Auth and PostgreSQL; no service-role key, Monnify credential, or other server secret belongs in the browser or this repository.

1. Create a Supabase project and apply every SQL migration in the exact filename order below. Review the project before applying them; the migrations modify account, education, worker, newsroom, role, and Storage policies.
2. In Supabase Auth, require email confirmation, configure production SMTP, set the exact production site/redirect URLs, and enforce passwords of at least 12 characters. The local [`supabase/config.toml`](./supabase/config.toml) sets email confirmation and 12-character mixed-case/digit passwords for local parity; production Auth settings must be set separately.
3. Before any public signup, create and verify the intended first CEO account using Supabase Auth, then run [`supabase/bootstrap/first_ceo.sql`](./supabase/bootstrap/first_ceo.sql) once in the privileged Supabase SQL Editor after replacing its email placeholder. It aborts if the account is not verified, an administrator already exists, or the executive department is missing. This is a private operator action, not an endpoint; never add a public admin-registration route.
4. Put the project's **Project URL** and **publishable/anon key only** in `supabase-config.js`. These values are intended for browser use; never put a `service_role` key, database password, or provider secret there.
5. To add staff, first invite/create and verify the person's Auth account through Supabase Auth. The IDN worker form assigns a department and role to an existing verified account; it does not create Auth identities or set passwords. Do not send passwords through IDN.
6. Deploy the static site over HTTPS. Review the pre-launch drafts [`terms.html`](./terms.html) and [`privacy.html`](./privacy.html) with qualified counsel and replace them with approved policies before enabling public signup.

### Migration order

1. `20261025071400_account_foundation.sql` — profiles, role enum, protected role/profile data, and new-account trigger.
2. `20261025074100_academy_foundation.sql` — curriculum, learning, submissions, and practice schema and policies.
3. `20261115073000_dashboard_foundation.sql` — departments, workers/tasks, newsroom articles, review history, base RPCs, and RLS.
4. `20261115100000_dashboard_permission_hardening.sql` — authenticated self-role reads, admin worker-role assignment, and initial article policy tightening.
5. `20261115110000_newsroom_deployment_hardening.sql` — active-role enforcement, row-level task/article privacy, controlled workflow RPCs, article history, and Storage policy/bucket.

The newer migrations are incremental. Do not skip earlier migrations or run them out of order.

The account migration creates profiles on signup, enforces case-insensitive unique usernames, restricts profile access to the verified account owner, and keeps roles in a separate table. New users receive only the `user` role. The first CEO bootstrap is deliberately manual and restricted to a privileged SQL operator; there is no public admin bootstrap API.

The newsroom and worker-management migrations add role-gated worker records, assignment tasks, article drafts, approval logs, and publication controls. The final migration restricts worker-directory access to active CEO/admins, limits task reads to the assignee and CEO/admin, revokes browser table writes for tasks/articles, and routes mutations through permission-checked RPCs. Suspended and removed staff lose their role grant. Article publication is only through CEO/admin RPCs, and public reads are limited to rows whose status is `published`.

The `idn-news-media` Storage bucket is public-read so published articles can display their media. Upload, update, and delete require an active editor/CEO role; non-admin staff can only write under their own Auth user-ID folder. All uploaded files are therefore publicly retrievable by URL, including media attached to drafts. Upload only cleared material, and do not treat this bucket as private storage. Images and videos are limited to the configured MIME types and 50 MB each.

Implemented in this stage: email/password signup and sign-in, email verification flow, password reset/change, sign-out, profile editing, session persistence choice (current device or current browser session), and public contact/social identifiers in the footer. Login currently accepts email only; username-based sign-in needs a rate-limited server-side function and is not exposed through an unsafe public username lookup.

The Academy migration creates a versioned curriculum catalogue, syllabus and subject structures, topic/lesson content, assignments, student submissions, question metadata, answer keys in a non-public schema, student progress, practice attempts, and content audit records. RLS limits draft content changes to editors/admins and student records to their owners. Practice RPCs withhold answer keys until an attempt is submitted. A lesson cannot be published unless its syllabus/topic are verified, a reviewer is recorded, complete lesson sections exist, and reviewed questions with answer keys and an assignment rubric are present.

The seeded Primary/JSS/SSS and exam-preparation rows are navigation levels, not a claim that each level's syllabus is complete. The Government/Federalism reference lesson, questions, and assignment are original **drafts** attached to a JAMB IBASS source record. The official [JAMB IBASS portal](https://ibass.jamb.gov.ng/) was reachable, but the subject-specific syllabus and year were not verified from the material inspected; NERDC's [curriculum information page](https://nerdc.gov.ng/content_manager/curriculum.html) did not expose a curriculum document there. Therefore the seed syllabus and lesson intentionally remain unpublished. The catalogue only shows content that has been independently verified and approved.

## Included preview features

- Responsive public newsroom homepage with story search, category filtering, sorting, load more, and readable article dialogs.
- Supabase-backed curriculum filters and published lesson display, with account-backed lesson completion once reviewed course content is published.
- Server-side practice submission, scoring, and post-submission answer review for approved lesson questions.
- Original sample practice quiz with answer explanations and an in-browser score.
- Illustrative scholarship listings linking to programme sources.
- Mobile navigation, light/dark theme toggle, accessible controls, and reserved advertising placement.

## Not yet implemented or configured

The worker and newsroom UI is now wired to database RPCs and the public newsroom reads published articles when Supabase is available, but this implementation has **not** been validated against a running Supabase database in this environment. Do not treat it as production-ready until the migrations are applied to a disposable local project and a configured staging project, and the role/RLS and publishing tests pass. Worker Auth accounts still need to be created or invited in the Supabase Auth dashboard before a CEO can assign their existing account ID. The first CEO SQL bootstrap must be performed by an authorized operator.

`supabase-config.js` is intentionally blank until a project is selected. Production SMTP, site/redirect URLs, database backups, monitoring, MFA policy for executives, legal review, account deletion/data-retention controls, production reporting, and abuse protections are not configured. The CEO dashboard does not manage every site setting. Uploaded Storage media is public by design. Newsletter delivery, payments, Monnify integrations, and audio/radio playback are not connected.

Demo stories, dates, and scholarship listings are not verified live information. The account dashboard does not include bookmarks, learning history, purchases, or newsletter management. There is no visual Academy authoring/review dashboard, timed multi-topic exam centre, teacher grading interface, study planner, curriculum source/version importer, or complete curriculum for all levels and subjects. The seeded Government reference topic is not a complete subject and must not be advertised as such; it remains a draft pending expert validation against current authoritative material. Public news must remain accessible without account or payment middleware.
