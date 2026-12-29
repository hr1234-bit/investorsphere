# Swetark InvestorSphere

Preview website for Swetark InvestorSphere, the investor connectivity platform of the Swetark Global Ecosystem.

**Status:** preview. The secure production platform is not built yet, and no investment product is open for participation through this site.

## What works

- Know Yourself: twelve questions, an investor profile and product preference checks
- Interest registration, requests and a personal calendar
- Six product pages in the approved order
- Portfolio, regional fund, Swetark CIC and product dashboards, which stay empty until the admin publishes records
- Admin portal: programme access, valuations, enterprises, group companies, notices and the four enterprise reports. The team drafts, the admin publishes, and only investors with access can read
- Access rules and a guided tour

## Where data is kept

- Only the home page is public. Other pages open after sign-up or sign-in.
- Accounts, investor profiles, requests and replies are saved in the InvestorSphere Supabase project. Database rules let each person read only their own; team members can read all. The page lock itself is for navigation, since this code is public; the database rules protect the data.
- `app_settings` holds the switches: `registration_open`, `require_two_step`, `web_forms_open`. Turn two-step sign-in and email confirmation on before collecting real details.
- Know Yourself answers and calendar dates stay in the visitor's own browser.
- This is a preview: use sample details, not real personal or financial information. "Preview as" is only shown to the team and is not a security control.

## Files

- `index.html`, `app.js`: the website
- `account.html`, `account.js`: sign-in and the team inbox
- `admin.html`, `admin.js`: the admin portal at `/admin`. Only the account marked `is_admin` in the `staff` table gets in, and the database enforces it
- `404.html`: page not found, and sends `/admin/` to the portal
- `reports.js`: the fields of the four reports, shared by the platform and the admin portal
- `config.js`: Supabase address and publishable key (public by design; never add a secret key)
- `styles.css`: the design
- `logo-on-dark.png`, `logo-on-light.png`, `favicon.png`: logo versions
