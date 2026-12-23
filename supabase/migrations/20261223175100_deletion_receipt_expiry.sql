-- Recovery checks expire at 24 hours independently of physical cleanup.
CREATE EXTENSION IF NOT EXISTS pg_cron;
SELECT cron.schedule('chordcrack-expire-deletion-receipts', '7 * * * *',
  $$DELETE FROM chordcrack_private.deletion_receipts WHERE expires_at <= now()$$);
