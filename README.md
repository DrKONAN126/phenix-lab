# PHÉNIX LAB

Static dental prosthetics management app for Cabinet Dentaire Le Phénix.

## First installation

1. In the Supabase project SQL Editor, run [supabase/schema.sql](supabase/schema.sql).
2. In Supabase **Authentication → URL Configuration**, set the Site URL to the published GitHub Pages URL and allow that same URL as a redirect.
3. Open the site and sign up with the owner's email. New accounts remain inactive until explicitly approved.
4. In Supabase SQL Editor, promote only that intended account (replace the email):
   `update public.cabinet_members set role = 'admin', active = true, updated_at = now() where lower(email) = lower('owner@example.com');`
5. Sign in again. Other staff request access from the login screen. An administrator approves each account and assigns its role in **Administration → Utilisateurs**.
6. Import the clinic workbook after signing in.

The application uses Supabase Auth, PostgreSQL row-level security, a private attachment bucket, and shared records. Data changes are synchronized to the cabinet database and checked against a row revision to detect simultaneous edits.

## Data and privacy

The repository and published files contain no patient records, database exports, passwords, or service-role keys. The browser app includes only the Supabase project URL and publishable key; PostgreSQL row-level security protects records by cabinet role. Attachments are stored in a private Supabase bucket. Never commit the source workbook or a database export.

## Deployment

GitHub Actions publishes `dist/` to GitHub Pages on pushes to `main`. Choose **Settings → Pages → GitHub Actions** if Pages asks for a publishing source.
