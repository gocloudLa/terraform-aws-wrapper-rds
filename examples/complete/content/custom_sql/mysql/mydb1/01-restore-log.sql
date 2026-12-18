-- Runs as the admin user in the restored database, after the dump is loaded.
CREATE TABLE IF NOT EXISTS restore_log (
  restored_at DATETIME NOT NULL
);
INSERT INTO restore_log (restored_at) VALUES (NOW());
