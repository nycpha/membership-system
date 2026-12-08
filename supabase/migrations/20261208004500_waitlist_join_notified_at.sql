-- waitlists.join_notified_at: when admins and captains were last notified that this
-- member joined this waitlist.
--
-- /api/join-waitlist skips re-sending those notifications when a member leaves and
-- rejoins within 24 hours of the last one. The window is measured from this column
-- (not joined_at, which every rejoin resets), and an admin or captain removal clears
-- it, so a rejoin after that always notifies.
--
-- Additive, nullable, no default, nothing destructive: safe to apply early. Existing
-- rows stay NULL, which means "notify on the next join". The column inherits the
-- table's existing grants (waitlists is written with the service role).

ALTER TABLE public.waitlists ADD COLUMN IF NOT EXISTS join_notified_at timestamptz;

COMMENT ON COLUMN public.waitlists.join_notified_at IS
  'When admins and captains were last notified of this member joining; NULL means notify on the next join. Cleared by an admin or captain removal.';
