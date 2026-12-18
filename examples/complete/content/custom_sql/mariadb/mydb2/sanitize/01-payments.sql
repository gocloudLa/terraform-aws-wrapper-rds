-- Masks card numbers (keeps the last 4 digits) and removes the card holder.
-- Does nothing when the table does not exist yet. Adapt names to your schema.
SET @payments_exists = (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name = 'payments');
SET @statement = IF(
  @payments_exists = 1,
  'UPDATE payments SET card_number = CONCAT(''************'', RIGHT(card_number, 4)), card_holder = NULL',
  'DO 0'
);
PREPARE sanitize FROM @statement;
EXECUTE sanitize;
DEALLOCATE PREPARE sanitize;
