-- Read-only analytics role for the Grafana product dashboard (monitoring/).
--
-- The dashboard needs three numbers - activation, session completion and 7-day return - and all of
-- them can be computed from WHO signed up and WHEN, and WHEN each interview was started, submitted
-- and ended. It must never see what people said or drew.
--
-- ossature_analytics therefore gets:
--   * LOGIN, no superuser, NOBYPASSRLS (it obeys row-level security like everyone else);
--   * column-level SELECT on exactly the non-personal columns below - NOT email, display_name,
--     password_hash, transcripts, diagrams, reference solutions or debriefs;
--   * a SELECT-only policy on the two tables it reads (V7 FORCEs row-level security, and with no
--     matching policy a role sees no rows at all - the same fail-closed default as everywhere else);
--   * nothing else: no INSERT/UPDATE/DELETE, no other table, no CREATE.
-- On top of that, every session it opens is read-only and time-boxed, so a bad dashboard query can
-- neither change data nor hog the database.
--
-- Production refuses to start with the development password (ProductionSafetyCheck).

DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'ossature_analytics') THEN
        CREATE ROLE ossature_analytics LOGIN PASSWORD '${analyticsDbPassword}'
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS CONNECTION LIMIT 5;
    END IF;
END
$$;

ALTER ROLE ossature_analytics SET default_transaction_read_only = on;
ALTER ROLE ossature_analytics SET statement_timeout = '15s';
ALTER ROLE ossature_analytics SET idle_in_transaction_session_timeout = '30s';

GRANT USAGE ON SCHEMA public TO ossature_analytics;

-- Column-level grants: the only columns this role can ever select.
GRANT SELECT (id, created_at)                                        ON users              TO ossature_analytics;
GRANT SELECT (id, user_id, started_at, submitted_at, ended_at)       ON interview_sessions TO ossature_analytics;

-- Row-level security is FORCEd on both tables (V7): allow this role to read rows, nothing more.
CREATE POLICY users_analytics_read    ON users              FOR SELECT TO ossature_analytics USING (true);
CREATE POLICY sessions_analytics_read ON interview_sessions FOR SELECT TO ossature_analytics USING (true);
