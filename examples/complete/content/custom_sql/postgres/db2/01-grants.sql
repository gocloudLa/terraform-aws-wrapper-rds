-- Runs as the admin user in the restored database, after the dump is loaded.
-- The database belongs to usr2 (owner); here the other users get their permissions.

-- usr1: read only
GRANT USAGE ON SCHEMA public TO usr1;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO usr1;

-- usr3: read and write
GRANT USAGE ON SCHEMA public TO usr3;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO usr3;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO usr3;

-- Tables created later by the owner
ALTER DEFAULT PRIVILEGES FOR ROLE usr2 IN SCHEMA public GRANT SELECT ON TABLES TO usr1;
ALTER DEFAULT PRIVILEGES FOR ROLE usr2 IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO usr3;
ALTER DEFAULT PRIVILEGES FOR ROLE usr2 IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO usr3;
