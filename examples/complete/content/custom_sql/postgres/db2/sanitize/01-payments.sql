-- Masks card numbers (keeps the last 4 digits) and removes the card holder.
-- Does nothing when the table does not exist yet. Adapt names to your schema.
DO $$
BEGIN
  IF to_regclass('public.payments') IS NOT NULL THEN
    UPDATE public.payments
    SET card_number = '************' || right(card_number, 4),
        card_holder = NULL;
  END IF;
END
$$;
