-- Apply in one transaction. Keep the API path and social columns for installed clients.
SET LOCAL lock_timeout = '5s';
LOCK TABLE public.user_privacy_settings IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.user_privacy_settings'::regclass)
     OR has_schema_privilege('authenticated','chordcrack_private','USAGE')
     OR has_schema_privilege('anon','chordcrack_private','USAGE') THEN
    RAISE EXCEPTION 'Expected RLS and a private schema';
  END IF;
END $$;

-- Keep the table OID and dependencies (leaderboard, stats policy, deletion guard).
ALTER TABLE public.user_privacy_settings SET SCHEMA chordcrack_private;
REVOKE ALL ON chordcrack_private.user_privacy_settings FROM PUBLIC,anon,authenticated;
GRANT SELECT,DELETE ON chordcrack_private.user_privacy_settings TO authenticated;
CREATE VIEW public.user_privacy_settings WITH (security_invoker=true,security_barrier=true) AS
SELECT user_id, share_stats, show_on_leaderboard, allow_friend_requests,
       CASE WHEN user_id=(SELECT auth.uid()) THEN data_processing_consent END AS data_processing_consent,
       CASE WHEN user_id=(SELECT auth.uid()) THEN marketing_emails END AS marketing_emails,
       CASE WHEN user_id=(SELECT auth.uid()) THEN updated_at END AS updated_at
FROM chordcrack_private.user_privacy_settings;
ALTER VIEW public.user_privacy_settings ALTER COLUMN share_stats SET DEFAULT true;
ALTER VIEW public.user_privacy_settings ALTER COLUMN show_on_leaderboard SET DEFAULT true;
ALTER VIEW public.user_privacy_settings ALTER COLUMN allow_friend_requests SET DEFAULT true;
ALTER VIEW public.user_privacy_settings ALTER COLUMN data_processing_consent SET DEFAULT true;
ALTER VIEW public.user_privacy_settings ALTER COLUMN marketing_emails SET DEFAULT false;
REVOKE ALL ON public.user_privacy_settings FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.user_privacy_settings TO authenticated;

-- Only computed columns need a write bridge. DELETE uses the original RLS policy.
CREATE FUNCTION chordcrack_private.save_preferences() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE owner_id uuid := auth.uid();
BEGIN
  IF owner_id IS NULL OR NEW.user_id IS DISTINCT FROM owner_id
     OR (TG_OP='UPDATE' AND OLD.user_id IS DISTINCT FROM owner_id) THEN
    RAISE EXCEPTION 'Owner required' USING ERRCODE='42501';
  END IF;
  IF TG_OP='INSERT' THEN
    INSERT INTO chordcrack_private.user_privacy_settings
      (user_id,share_stats,show_on_leaderboard,allow_friend_requests,data_processing_consent,marketing_emails,updated_at)
    VALUES(owner_id,NEW.share_stats,NEW.show_on_leaderboard,NEW.allow_friend_requests,
           NEW.data_processing_consent,NEW.marketing_emails,now())
    RETURNING user_id,share_stats,show_on_leaderboard,allow_friend_requests,
              data_processing_consent,marketing_emails,updated_at INTO NEW;
  ELSE
    UPDATE chordcrack_private.user_privacy_settings SET
      share_stats=NEW.share_stats,show_on_leaderboard=NEW.show_on_leaderboard,
      allow_friend_requests=NEW.allow_friend_requests,data_processing_consent=NEW.data_processing_consent,
      marketing_emails=NEW.marketing_emails,updated_at=now()
    WHERE user_id=owner_id RETURNING user_id,share_stats,show_on_leaderboard,allow_friend_requests,
              data_processing_consent,marketing_emails,updated_at INTO NEW;
    IF NOT FOUND THEN RETURN NULL; END IF;
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION chordcrack_private.save_preferences() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER save_preferences INSTEAD OF INSERT OR UPDATE ON public.user_privacy_settings
FOR EACH ROW EXECUTE FUNCTION chordcrack_private.save_preferences();
NOTIFY pgrst,'reload schema';
