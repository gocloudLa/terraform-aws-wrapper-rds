-- Anonymizes the personal data of the users table before the dump is published.
-- Does nothing when the table does not exist yet. Adapt names to your schema.
DO $$
BEGIN
  IF to_regclass('public.users') IS NOT NULL THEN
    UPDATE public.users
    SET name  = 'User ' || id,
        email = 'user' || id || '@example.com',
        phone = NULL;
  END IF;
END
$$;
