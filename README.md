<h1 align="center">StartupMinds</h1>
<p align="center"><b>AI-assisted fundraising workflow portfolio</b><br/>A multi-role web application for startup profiles, pitch assessment, investor discovery and structured collaboration.</p>
<p align="center"><a href="https://startup-minds.vercel.app/"><img src="https://img.shields.io/badge/Live_Interface-2563EB?style=flat-square&logo=vercel&logoColor=white" alt="Live Interface"/></a> <a href="https://github.com/shayantanghosh-dev/startup-minds/actions/workflows/ci.yml"><img src="https://github.com/shayantanghosh-dev/startup-minds/actions/workflows/ci.yml/badge.svg" alt="CI"/></a> <a href="https://nextjs.org/docs"><img src="https://img.shields.io/badge/Next.js_15-111827?style=flat-square&logo=nextdotjs&logoColor=white" alt="Next.js 15"/></a> <a href="https://www.typescriptlang.org/docs/"><img src="https://img.shields.io/badge/TypeScript-3178C6?style=flat-square&logo=typescript&logoColor=white" alt="TypeScript"/></a> <a href="https://supabase.com/docs"><img src="https://img.shields.io/badge/Supabase-259D73?style=flat-square&logo=supabase&logoColor=white" alt="Supabase"/></a> <a href="https://console.groq.com/docs"><img src="https://img.shields.io/badge/Groq-F55036?style=flat-square&logo=groq&logoColor=white" alt="Groq"/></a></p>
<p align="center"><a href="#overview">Overview</a> · <a href="#product-modules">Modules</a> · <a href="#architecture">Architecture</a> · <a href="#local-setup">Setup</a> · <a href="#verification-and-operations">Verification</a> · <a href="#deployment-and-verification">Deployment</a></p>

![StartupMinds live landing page](docs/screenshots/landing.jpg)

## Overview

StartupMinds explores the product and technical challenges of connecting founders, investors and expert reviewers. It organizes role-specific onboarding, pitch assessment, discovery and collaboration into a shared application. The deployed landing experience is a **portfolio demonstration**, not an investment service, verified investor network or provider of financial recommendations.

[Explore the live interface](https://startup-minds.vercel.app/) and use the founder/investor onboarding screens to inspect the design. Do not submit identity documents, real investment information or confidential pitches.

![Live role selection and account registration](docs/screenshots/registration.jpg)

Public landing and registration views were captured on 29 December 2026; authenticated end-to-end workflows were not verified by these images.

## Product modules

| Persona | Implemented application surfaces |
|---|---|
| Founder | Startup profile, pitch workflow, investor connections, data rooms, messages and analytics |
| Investor | Thesis / preference settings, discover, matching, leaderboard, portfolio and CRM interfaces |
| Reviewer | Pitch queue, detail, review history and analytics |
| Admin / super-admin | User, startup, pitch, review, investor, announcement and reporting views |
| AI assistance | Structured pitch assessment, illustrative health scoring and matching explanations |

The source uses Groq inference in `lib/ai/gemini.ts` (despite that legacy filename and Gemini branding on the UI). The route checks server-side `GROQ_API_KEY`. Actual provider responses and scoring validity depend on configured infrastructure. Sample scores in the landing page are illustrative.

## Architecture

```mermaid
flowchart LR
    U["Founder / Investor / Reviewer / Admin"] --> W["Next.js App Router"]
    W --> M["Supabase session middleware"]
    M --> R["Role-specific dashboards and API routes"]
    R --> D[("Supabase PostgreSQL and Auth")]
    R --> S["Supabase Storage"]
    R --> AI["AI inference adapter / Groq"]
    R --> E["Optional email and event integrations"]
```

| Layer | Stack |
|---|---|
| UI | React 19, Next.js 15, TypeScript, Tailwind, Radix / Base UI |
| State / forms | TanStack Query, Zustand, React Hook Form, Zod |
| Auth / database | Supabase SSR, Auth, PostgreSQL, migrations and RLS |
| AI | Groq SDK and structured JSON prompts |
| Deployment | GitHub Actions and Vercel |

## Repository layout

- `app/(auth)/` — authentication and registration routes.
- `app/(dashboard)/dashboard/` — founder, investor, reviewer and administrative surfaces.
- `app/api/` — pitch assessment, matchmaking, notifications and other server routes.
- `components/` — dashboard and shared UI components.
- `lib/ai/`, `lib/supabase/` — inference and service adapters.
- `supabase/migrations/` — relational schema, policies, auth and automation triggers.

## Local setup

Use Node.js 20+ and a fresh, isolated Supabase development project.

```bash
git clone https://github.com/shayantanghosh-dev/startup-minds.git
cd startup-minds
npm ci
npm run type-check
npm run lint
npm run build
npm run dev
```

Configure `.env.local` first: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, appropriate server-only `SUPABASE_SERVICE_ROLE_KEY` and `GROQ_API_KEY`; configure other integrations only when needed. Review all SQL in [supabase/migrations](supabase/migrations) and apply in order to the disposable database. Set precise auth redirect URLs and private storage policies. [SETUP.md](SETUP.md) contains older setup notes; the current AI adapter source is authoritative for provider configuration.

Do not expose the service-role key or inference key in client bundles. Do not run seeds against an existing database without a backup.

## Verification and operations

- Account and RPC authorization changes are recorded in [Production migration history](supabase/production-migrations/README.md); the live database migrations included transactional isolation checks and rolled-back synthetic registration tests.
- Run `node --test tests/security-requests.test.mjs` on Node 24 for the request-validation, fail-closed cron and email template escaping tests.
- The AI analysis endpoint requires an active founder account and a pitch belonging to that founder. The database enforces a bounded analysis allowance per account. Server-side provider and cron secrets must remain outside source control.
- This remains an isolated free-tier portfolio demo. Durability, password leak protection, email/OAuth delivery, storage, and all authenticated user journeys require further validation. The historical schema migration gap must be reconciled before a clean rebuild.
- Recovery: keep SQL migration versions and deployment commit references; verify export and restore on a separate disposable database before relying on recovery in production.

## Deployment and verification

The public experience is deployed to Vercel. The landing and role registration screens were inspected live. OAuth, email delivery, storage access, cross-role and cross-account authorization, server-side AI access, KYC controls and all authenticated workflows still need independent end-to-end validation before publishing as a real investment platform. The live demo does not warrant investment outcomes. All assessment results require human review.

---

<p align="center"><sub>Built by <a href="https://github.com/shayantanghosh-dev">Shayantan Ghosh</a> · Full-stack product and workflow engineering</sub></p>
