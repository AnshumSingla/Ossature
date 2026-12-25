# Product dashboard (Grafana)

One dashboard, **Ossature — Product**, answering three questions about the product from the data it already
stores: do people who sign up actually try an interview (**activation**), do they finish it (**session
completion**), and do they come back (**7-day return**).

It reads Postgres directly through a read-only role. There is no extra tracking code in the app and no
third-party analytics.

## Run it

```bash
docker compose up -d postgres
cd backend && ./mvnw spring-boot:run      # once: migration V12 creates the read-only role
docker compose --profile monitoring up -d grafana
```

Open http://localhost:3000 (login `admin` / `admin` locally; Grafana offers to change it — you can skip that on a
loopback-only dev box). The dashboard is the home page and lives in the **Ossature** folder.

Grafana is bound to `127.0.0.1` only. Everything is provisioned from files in this folder, so the dashboard and
datasource survive `docker compose down -v`:

| Path | What |
|---|---|
| `grafana/provisioning/datasources/ossature-postgres.yml` | the Postgres datasource (connects as `ossature_analytics`) |
| `grafana/provisioning/dashboards/ossature.yml` | tells Grafana to load the JSON below |
| `grafana/dashboards/ossature-product.json` | the dashboard; **the source of truth** (edits made in the UI are not saved) |

## What the numbers mean

| Metric | Definition |
|---|---|
| **Activation** | % of users who signed up in the selected range and have started at least one interview. |
| **Completion** | % of interviews started in the range that the candidate **completed by ending the session**. Ending produces the debrief; if the model fails, the interview still ends. Interviews left open count against it. |
| **7-day return** | Of users who signed up in the range **at least 7 days ago**, the % who started another interview between 24 hours and 7 days after signing up. |
| Funnel | Per user: signed up → started an interview → submitted a diagram → completed an interview. |

The counts (signups, interviews started/completed, 7-day cohort) sit next to the rates on purpose: a rate over a
handful of users is an anecdote. Accounts deleted via *Your data* disappear from every metric, and nothing is
estimated or back-filled.

## How it looks

Numbers and bars are neutral. The app's own amber (`#f0b983`) marks **completed** interviews and nothing else: the
completion rate, the completed count, the completed line in *Daily activity* and the last bar of the funnel. The
colours are tuned for Grafana's dark theme (the default); amber on a white light theme has low contrast.
Grafana's own interface (sidebar, header, fonts) is stock and not restyled. Only the panels in
`ossature-product.json` are styled.

## Privacy: what the dashboard can see

Migration `V12__analytics_role.sql` creates `ossature_analytics` with **column-level** `SELECT` on exactly:

- `users`: `id`, `created_at`
- `interview_sessions`: `id`, `user_id`, `started_at`, `submitted_at`, `ended_at`

It cannot read emails, names, password hashes, transcripts, diagrams, reference solutions or debriefs, cannot write
anything, and cannot touch any other table. It is not a superuser, does not bypass row-level security (it has its own
`SELECT`-only policies), is limited to 5 connections, and every session it opens is read-only with a 15 s statement
timeout. `AnalyticsRoleTest` asserts all of this against a real Postgres.

## Trying it without real users

`scripts/analytics_demo_data.sql` inserts 40 **fake** users (`demo+N@analytics.invalid`) and plausible sessions so the
panels have something to show; `scripts/analytics_demo_data_clear.sql` removes them.

```bash
docker exec -i ossature-postgres psql -U ossature -d ossature < scripts/analytics_demo_data.sql
docker exec -i ossature-postgres psql -U ossature -d ossature < scripts/analytics_demo_data_clear.sql
```

Never present demo numbers as real usage. Clear them before quoting anything from this dashboard.

## Before using this beyond a laptop

- Set `ANALYTICS_DB_PASSWORD` (the `prod` profile refuses to start with the default) and `GRAFANA_ADMIN_PASSWORD`.
- The role's password is set when the role is first created; to change it later run
  `ALTER ROLE ossature_analytics PASSWORD '...'` as the owner, then update Grafana's environment.
- Put Grafana behind HTTPS and real authentication, and set the datasource's `sslmode` to `require`.

## Not covered yet

This is a *product* dashboard. Operational metrics (request latency, error rates, LLM calls and spend, Council
duration) are not here; they need the services to expose metrics (Prometheus) and are a separate piece of work.
