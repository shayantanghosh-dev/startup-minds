# StartupMinds — Fundraising Workflow Portfolio

[Live interface](https://startup-minds.vercel.app/) · Next.js App Router, TypeScript, Supabase, Gemini integration.

StartupMinds demonstrates a multi-role founder, investor and reviewer workflow: startup profiles, pitch submissions, structured AI-assisted assessment, matching, messaging, deal rooms, and administrative screens. It is an engineering portfolio project, not an investment platform or a verified network. The sample health score on the landing page is illustrative. Do not submit real identity documents, confidential business files, or investment information to the free hosted demo.

## Local development

- Install dependencies with `npm ci` (or the package manager used by the lockfile).
- Configure a dedicated Supabase development project, its public URL and anon key, and any required server-side AI integration variables. Keep private keys out of GitHub.
- Apply the project schema/migrations to the development database before testing authenticated workflows.
- Run `npm run type-check`, `npm run lint`, `npm run build`, and `npm run dev`.

The public landing and sign-in interfaces are deployable on Vercel. OAuth, email confirmation, verification, AI and authenticated roles must be tested against a configured environment; external provider availability is not implied by the landing page.
