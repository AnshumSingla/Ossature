-- FAKE DATA for trying out the Grafana dashboard locally. Never present these numbers as real usage.
--
-- Inserts 40 users (demo+N@analytics.invalid, display name "DEMO N") spread over the last 28 days,
-- with interviews that start, get submitted and get ended at plausible rates, and a minority who
-- come back within a week. Safe to re-run: it removes its own earlier rows first.
-- Remove it all with scripts/analytics_demo_data_clear.sql.
--
--   docker exec -i ossature-postgres psql -U ossature -d ossature < scripts/analytics_demo_data.sql
--
-- Runs as the schema owner (which bypasses row-level security); never run it against a real database.

BEGIN;

DELETE FROM interview_sessions WHERE user_id IN (SELECT id FROM users WHERE email LIKE 'demo+%@analytics.invalid');
DELETE FROM users WHERE email LIKE 'demo+%@analytics.invalid';

SELECT setseed(0.42);  -- reproducible

INSERT INTO users (email, display_name, created_at)
SELECT 'demo+' || g || '@analytics.invalid', 'DEMO ' || g, now() - random() * interval '28 days'
FROM generate_series(1, 40) g;

-- First interview: about 70% of users start one, within two hours of signing up.
INSERT INTO interview_sessions (user_id, question_id, state, started_at, submitted_at, ended_at)
SELECT u.id, q.id,
       CASE WHEN r.o < 0.60 THEN 'ENDED' WHEN r.o < 0.75 THEN 'SUBMITTED' ELSE 'ACTIVE' END,
       r.started,
       CASE WHEN r.o < 0.75 THEN r.started + interval '25 minutes' END,
       CASE WHEN r.o < 0.60 THEN r.started + interval '34 minutes' END
FROM users u
CROSS JOIN LATERAL (SELECT random() AS o, LEAST(u.created_at + random() * interval '2 hours', now() - interval '1 hour') AS started) r
CROSS JOIN LATERAL (SELECT id FROM questions WHERE status = 'APPROVED' ORDER BY random() LIMIT 1) q
WHERE u.email LIKE 'demo+%@analytics.invalid' AND random() < 0.70;

-- Return visits: about a third of those users come back 1-6 days after signing up (if that is in the past).
INSERT INTO interview_sessions (user_id, question_id, state, started_at, submitted_at, ended_at)
SELECT u.id, q.id,
       CASE WHEN r.o < 0.65 THEN 'ENDED' ELSE 'ACTIVE' END,
       r.started,
       CASE WHEN r.o < 0.65 THEN r.started + interval '24 minutes' END,
       CASE WHEN r.o < 0.65 THEN r.started + interval '31 minutes' END
FROM users u
CROSS JOIN LATERAL (SELECT random() AS o, u.created_at + interval '1 day' + random() * interval '5 days' AS started) r
CROSS JOIN LATERAL (SELECT id FROM questions WHERE status = 'APPROVED' ORDER BY random() LIMIT 1) q
WHERE u.email LIKE 'demo+%@analytics.invalid'
  AND EXISTS (SELECT 1 FROM interview_sessions s WHERE s.user_id = u.id)
  AND random() < 0.35
  AND r.started < now();

COMMIT;

SELECT (SELECT count(*) FROM users WHERE email LIKE 'demo+%@analytics.invalid') AS demo_users,
       (SELECT count(*) FROM interview_sessions s JOIN users u ON u.id = s.user_id
         WHERE u.email LIKE 'demo+%@analytics.invalid') AS demo_sessions;
