# Swetark InvestorSphere

Preview website for Swetark InvestorSphere, the investor connectivity platform of the Swetark Global Ecosystem.

**Status:** preview. The secure production platform is not built yet, and no investment product is open for participation through this site.

## What works

- Know Yourself: twelve questions, an investor profile and product preference checks
- Interest registration, requests and a personal calendar
- Six product pages in the approved order
- Portfolio, regional fund, Swetark CIC and product dashboards, which stay empty until records are approved
- Team desk: add records, prepare the four enterprise reports, verify, approve and publish them
- Access rules and a guided tour

## Where data is kept

- Registrations and requests from the website forms are saved in the InvestorSphere Supabase project. Visitors can add an entry but cannot read any. Only team members who sign in can read them. Two-step sign-in is a setting (`require_two_step` in `app_settings`); turn it on before collecting real details.
- Know Yourself answers, calendar dates and Team desk records stay in the visitor's own browser.
- This is a preview: use sample details, not real personal or financial information. The roles under "View as" are for viewing the design and are not security controls.

## Files

- `index.html`, `app.js`: the website
- `account.html`, `account.js`: sign-in and the team inbox
- `config.js`: Supabase address and publishable key (public by design; never add a secret key)
- `styles.css`: the design
- `logo-on-dark.png`, `logo-on-light.png`, `favicon.png`: logo versions
