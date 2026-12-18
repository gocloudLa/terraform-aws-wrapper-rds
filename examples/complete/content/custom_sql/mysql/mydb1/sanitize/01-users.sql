-- Anonymizes the personal data of the users table before the dump is published.
-- Does nothing when the table does not exist yet. Adapt names to your schema.
SET @users_exists = (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name = 'users');
SET @statement = IF(
  @users_exists = 1,
  'UPDATE users SET name = CONCAT(''User '', id), email = CONCAT(''user'', id, ''@example.com''), phone = NULL',
  'DO 0'
);
PREPARE sanitize FROM @statement;
EXECUTE sanitize;
DEALLOCATE PREPARE sanitize;
