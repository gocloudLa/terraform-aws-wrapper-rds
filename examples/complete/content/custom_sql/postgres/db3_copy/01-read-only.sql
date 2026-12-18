-- Runs as the admin user in the restored database, after the dump is loaded.
-- Only for this copy: usr1 can read it, the original db3 is not affected.
GRANT USAGE ON SCHEMA public TO usr1;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO usr1;
