-- Removes everything scripts/analytics_demo_data.sql inserted (and nothing else).
--
--   docker exec -i ossature-postgres psql -U ossature -d ossature < scripts/analytics_demo_data_clear.sql

BEGIN;
DELETE FROM interview_sessions WHERE user_id IN (SELECT id FROM users WHERE email LIKE 'demo+%@analytics.invalid');
DELETE FROM users WHERE email LIKE 'demo+%@analytics.invalid';
COMMIT;

SELECT count(*) AS remaining_demo_users FROM users WHERE email LIKE 'demo+%@analytics.invalid';
