# Swetark InvestorSphere

Preview website for Swetark InvestorSphere, the investor connectivity platform of the Swetark Global Ecosystem.

**Status:** preview. The secure production platform is not built yet, and no investment product is open for participation through this site.

## What works

- Public pages: home, about, strategies, ecosystem, why InvestorSphere, knowledge, contact and privacy
- Investor portal: dashboard, Know Yourself, Know Your Investor, KYC status, six products, portfolio, performance, four reports, document vault, messages, notifications, calendar, knowledge, help and profile
- Admin portal at `/admin`: eighteen consoles, scoped team roles, drafts and approvals
- Not connected: email and mobile verification, video, e-signature, AI assistant, START, PartnerSphere, BusinessSphere. Payments, subscriptions and redemptions are left out by design

## Where data is kept

- Private pages open after sign-in. The page lock is for navigation, since this code is public. Database rules protect the data: each person reads only what was published to them.
- `app_settings` holds the switches. KYC upload cannot open until an approved privacy notice is published and two-step sign-in is required for the team.
- Calendar dates that visitors add stay in their own browser. Everything else is saved in Supabase.
- This is a preview: use sample details, not real personal or financial information.

## Files

- `index.html`, `app.js`: the website
- `account.html`, `account.js`: sign-in, sign-up and My profile
- `admin.html`, `admin.js`: the admin portal at `/admin`. Only people in the `staff` table get in, limited to their role, and the database enforces it
- `404.html`: page not found, and leads `/investor/...` and `/admin/...` addresses to the right page
- `reports.js`: the fields of the four reports, shared by the platform and the admin portal
- `pages.js` and the page `.html` files: public pages
- `config.js`: Supabase address and publishable key (public by design; never add a secret key)
- `styles.css`: the design
- `logo-on-dark.png`, `logo-on-light.png`, `favicon.png`: logo versions
