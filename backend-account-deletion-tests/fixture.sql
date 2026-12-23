CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth; CREATE SCHEMA storage;
CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$SELECT current_setting('request.jwt.claim.role',true)$$;
CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE TABLE auth.identities(id uuid PRIMARY KEY,user_id uuid REFERENCES auth.users ON DELETE CASCADE,provider text,identity_data jsonb);
CREATE TABLE auth.scim_users(id uuid PRIMARY KEY,user_id uuid REFERENCES auth.users ON DELETE SET NULL);
CREATE TABLE storage.buckets(id text PRIMARY KEY);
CREATE TABLE storage.objects(id uuid PRIMARY KEY,owner uuid,owner_id text);
CREATE TABLE public.user_stats(id uuid PRIMARY KEY,username text);
CREATE TABLE public.game_sessions(id uuid PRIMARY KEY,user_id uuid REFERENCES user_stats);
CREATE TABLE public.user_achievements(id uuid PRIMARY KEY,user_id uuid REFERENCES user_stats);
CREATE TABLE public.user_privacy_settings(user_id uuid PRIMARY KEY REFERENCES user_stats);
CREATE TABLE public.friends(id uuid PRIMARY KEY,user_id uuid REFERENCES user_stats,friend_id uuid REFERENCES user_stats);
CREATE TABLE public.profile_avatars(user_id uuid PRIMARY KEY REFERENCES user_stats ON DELETE CASCADE);
CREATE TABLE public.achievements(id uuid PRIMARY KEY);
CREATE TABLE public.daily_riff_results(user_id uuid PRIMARY KEY REFERENCES user_stats);
GRANT USAGE ON SCHEMA public,auth TO authenticated,service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO authenticated;
INSERT INTO auth.users VALUES ('11111111-1111-4111-8111-111111111111'),('22222222-2222-4222-8222-222222222222');
INSERT INTO public.user_stats VALUES ('11111111-1111-4111-8111-111111111111','owner'),('22222222-2222-4222-8222-222222222222','other');
INSERT INTO auth.identities VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','apple','{"sub":"apple-owner"}');
INSERT INTO public.game_sessions VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111');
INSERT INTO public.user_achievements VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111');
INSERT INTO public.user_privacy_settings VALUES ('11111111-1111-4111-8111-111111111111');
INSERT INTO public.profile_avatars VALUES ('11111111-1111-4111-8111-111111111111');
INSERT INTO public.daily_riff_results VALUES ('11111111-1111-4111-8111-111111111111');
INSERT INTO public.friends VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','11111111-1111-4111-8111-111111111111');
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
ALTER TABLE user_privacy_settings ADD share_stats boolean DEFAULT true,
 ADD show_on_leaderboard boolean DEFAULT true, ADD allow_friend_requests boolean DEFAULT true,
 ADD data_processing_consent boolean DEFAULT true, ADD marketing_emails boolean DEFAULT false,
 ADD updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE user_privacy_settings ENABLE ROW LEVEL SECURITY;
CREATE POLICY social ON user_privacy_settings FOR SELECT TO authenticated USING (true);
CREATE POLICY own ON user_privacy_settings TO authenticated USING (auth.uid()=user_id);
