
SET LOCAL lock_timeout = '5s';
-- Harden the remaining exposed server functions without changing trigger behavior.
ALTER FUNCTION public.update_startup_search_vector() SET search_path = '';
ALTER FUNCTION public.update_updated_at() SET search_path = '';
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_connection_request() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_event_registration() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.recompute_health_score_on_update() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.snapshot_pitch_on_update() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_reputation_on_bookmark() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_reputation_on_comment() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_reputation_on_connection() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_reputation_on_like() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_reputation_on_pitch_approval() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_startup_bookmark_count() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_startup_like_count() FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION public.compute_startup_health_score(p_startup_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_startup startups%ROWTYPE;
  v_pitch pitches%ROWTYPE;
  v_members_count INTEGER;
  v_profile_score INTEGER := 0;
  v_traction_score INTEGER := 0;
  v_team_score INTEGER := 0;
  v_investor_score INTEGER := 0;
  v_overall INTEGER := 0;
BEGIN
  IF auth.uid() IS NULL OR NOT (public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.startups s WHERE s.id=p_startup_id AND s.founder_id=auth.uid())) THEN
    RAISE EXCEPTION 'Not authorized to compute this score' USING ERRCODE='42501';
  END IF;
  SELECT * INTO v_startup FROM startups WHERE id = p_startup_id;
  SELECT * INTO v_pitch FROM pitches WHERE startup_id = p_startup_id ORDER BY created_at DESC LIMIT 1;
  SELECT COUNT(*) INTO v_members_count FROM startup_members WHERE startup_id = p_startup_id;

  IF v_startup.name IS NOT NULL THEN v_profile_score := v_profile_score + 5; END IF;
  IF v_startup.description IS NOT NULL AND length(v_startup.description) > 100 THEN v_profile_score := v_profile_score + 5; END IF;
  IF v_startup.logo_url IS NOT NULL THEN v_profile_score := v_profile_score + 5; END IF;
  IF v_startup.website IS NOT NULL THEN v_profile_score := v_profile_score + 5; END IF;
  IF v_startup.dpiit_number IS NOT NULL THEN v_profile_score := v_profile_score + 5; END IF;

  IF v_pitch.monthly_revenue IS NOT NULL AND v_pitch.monthly_revenue > 0 THEN v_traction_score := v_traction_score + 15; END IF;
  IF v_pitch.total_customers IS NOT NULL AND v_pitch.total_customers > 0 THEN v_traction_score := v_traction_score + 10; END IF;
  IF v_pitch.monthly_growth_rate IS NOT NULL AND v_pitch.monthly_growth_rate > 0 THEN v_traction_score := v_traction_score + 10; END IF;

  IF v_members_count >= 2 THEN v_team_score := v_team_score + 10; END IF;
  IF v_members_count >= 4 THEN v_team_score := v_team_score + 10; END IF;

  SELECT LEAST(20, COUNT(*) * 4) INTO v_investor_score FROM crm_records WHERE startup_id = p_startup_id;

  v_overall := v_profile_score + v_traction_score + v_team_score + v_investor_score;

  INSERT INTO startup_health_scores (
    startup_id, overall_score, traction_score, growth_score, team_quality_score,
    investor_activity_score, fundraising_readiness_score, engagement_score,
    business_model_score, market_opportunity_score, computed_at
  ) VALUES (
    p_startup_id, v_overall, v_traction_score, v_traction_score, v_team_score,
    v_investor_score, LEAST(v_profile_score * 2, 100), v_startup.total_likes,
    CASE WHEN v_pitch.revenue_model IS NOT NULL THEN 70 ELSE 30 END,
    CASE WHEN v_pitch.tam IS NOT NULL THEN 70 ELSE 30 END,
    now()
  )
  ON CONFLICT (startup_id) DO UPDATE SET
    overall_score = EXCLUDED.overall_score,
    traction_score = EXCLUDED.traction_score,
    growth_score = EXCLUDED.growth_score,
    team_quality_score = EXCLUDED.team_quality_score,
    investor_activity_score = EXCLUDED.investor_activity_score,
    fundraising_readiness_score = EXCLUDED.fundraising_readiness_score,
    engagement_score = EXCLUDED.engagement_score,
    business_model_score = EXCLUDED.business_model_score,
    market_opportunity_score = EXCLUDED.market_opportunity_score,
    computed_at = now();

  RETURN v_overall;
END;
$function$;
CREATE OR REPLACE FUNCTION public.get_founder_stats(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_startup_id UUID;
  v_result JSONB;
BEGIN
  IF auth.uid() IS NULL OR (auth.uid() IS DISTINCT FROM p_user_id AND NOT public.is_admin(auth.uid())) THEN RAISE EXCEPTION 'Not authorized to read founder statistics' USING ERRCODE='42501'; END IF;
  SELECT id INTO v_startup_id FROM startups WHERE founder_id = p_user_id LIMIT 1;
  IF v_startup_id IS NULL THEN RETURN '{}'::JSONB; END IF;

  SELECT jsonb_build_object(
    'total_views', COALESCE((SELECT total_views FROM startups WHERE id = v_startup_id), 0),
    'total_likes', COALESCE((SELECT total_likes FROM startups WHERE id = v_startup_id), 0),
    'total_bookmarks', COALESCE((SELECT total_bookmarks FROM startups WHERE id = v_startup_id), 0),
    'investor_matches', COALESCE((SELECT COUNT(*) FROM startup_matches WHERE startup_id = v_startup_id AND is_dismissed = false), 0),
    'deal_rooms', COALESCE((SELECT COUNT(*) FROM deal_rooms WHERE startup_id = v_startup_id), 0),
    'crm_interested', COALESCE((SELECT COUNT(*) FROM crm_records WHERE startup_id = v_startup_id), 0)
  ) INTO v_result;
  RETURN v_result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.get_startup_leaderboard(p_type text DEFAULT 'health_score'::text, p_industry text DEFAULT NULL::text, p_stage text DEFAULT NULL::text, p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, name text, slogan text, logo_url text, industry text, stage startup_stage, city text, health_score integer, total_views integer, total_likes integer, total_bookmarks integer, founder_name text, overall_score integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  RETURN QUERY
  SELECT
    s.id, s.name, s.slogan, s.logo_url, s.industry,
    s.stage, s.city, s.health_score,
    s.total_views, s.total_likes, s.total_bookmarks,
    u.full_name,
    COALESCE(hs.overall_score, 0)
  FROM startups s
  JOIN users u ON u.id = s.founder_id
  LEFT JOIN startup_health_scores hs ON hs.startup_id = s.id
  WHERE u.is_active AND
    (p_industry IS NULL OR s.industry = p_industry)
    AND (p_stage IS NULL OR s.stage::TEXT = p_stage)
  ORDER BY
    CASE p_type
      WHEN 'health_score' THEN COALESCE(hs.overall_score, 0)
      WHEN 'most_viewed' THEN s.total_views
      WHEN 'most_liked' THEN s.total_likes
      WHEN 'most_bookmarked' THEN s.total_bookmarks
      ELSE COALESCE(hs.overall_score, 0)
    END DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limit,20),1),100);
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.compute_startup_health_score(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.get_founder_stats(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.get_startup_leaderboard(text,text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.compute_startup_health_score(uuid), public.get_founder_stats(uuid), public.get_startup_leaderboard(text,text,text,integer) TO authenticated;
-- One bounded rate-limit row per account, no public table permissions.
CREATE TABLE public.pitch_analysis_rate_limits (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  window_start timestamptz NOT NULL DEFAULT now(),
  attempts integer NOT NULL CHECK (attempts BETWEEN 1 AND 3)
);
ALTER TABLE public.pitch_analysis_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pitch_analysis_rate_limits FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.claim_pitch_analysis_rate_limit() RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE caller uuid := auth.uid(); accepted integer;
BEGIN
  IF caller IS NULL OR NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id=caller AND u.is_active AND u.role='founder') THEN RETURN false; END IF;
  INSERT INTO public.pitch_analysis_rate_limits AS lim (user_id, window_start, attempts)
  VALUES (caller, now(),1)
  ON CONFLICT (user_id) DO UPDATE SET 
    window_start = CASE WHEN lim.window_start <= now() - interval '5 minutes' THEN now() ELSE lim.window_start END,
    attempts = CASE WHEN lim.window_start <= now() - interval '5 minutes' THEN 1 ELSE lim.attempts+1 END
  WHERE lim.window_start <= now() - interval '5 minutes' OR lim.attempts < 3
  RETURNING attempts INTO accepted;
  RETURN accepted IS NOT NULL;
END; $fn$;
REVOKE EXECUTE ON FUNCTION public.claim_pitch_analysis_rate_limit() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_pitch_analysis_rate_limit() TO authenticated;
-- Verify cross-account denial, rate-limit atomics and actual trigger path. Synthetic writes roll back.
DO $test$
DECLARE v_founder_id uuid; other_id uuid; startup_other uuid; deny_stats boolean := false; deny_score boolean := false; new_id uuid := gen_random_uuid();
BEGIN
  SELECT id INTO v_founder_id FROM public.users WHERE role='founder' AND is_active LIMIT 1;
  SELECT id INTO other_id FROM public.users WHERE role='founder' AND id<>v_founder_id LIMIT 1;
  SELECT id INTO startup_other FROM public.startups WHERE founder_id<>v_founder_id LIMIT 1;
  IF v_founder_id IS NULL OR other_id IS NULL OR startup_other IS NULL THEN RAISE EXCEPTION 'Regression fixtures unavailable'; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_founder_id::text,true);
  PERFORM set_config('request.jwt.claim.role','authenticated',true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.get_founder_stats(other_id);
  EXCEPTION WHEN insufficient_privilege THEN deny_stats := true;
  END;
  BEGIN
    PERFORM public.compute_startup_health_score(startup_other);
  EXCEPTION WHEN insufficient_privilege THEN deny_score := true;
  END;
  IF NOT deny_stats OR NOT deny_score THEN RAISE EXCEPTION 'Cross-account RPC authorization failed'; END IF;
  PERFORM public.get_founder_stats(v_founder_id);
  BEGIN
    IF NOT public.claim_pitch_analysis_rate_limit() THEN RAISE EXCEPTION 'First attempt blocked'; END IF;
    IF NOT public.claim_pitch_analysis_rate_limit() THEN RAISE EXCEPTION 'Second attempt blocked'; END IF;
    IF NOT public.claim_pitch_analysis_rate_limit() THEN RAISE EXCEPTION 'Third attempt blocked'; END IF;
    IF public.claim_pitch_analysis_rate_limit() THEN RAISE EXCEPTION 'Fourth attempt unexpectedly accepted'; END IF;
    RAISE no_data_found;
  EXCEPTION WHEN no_data_found THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('request.jwt.claim.role','anon',true);
  EXECUTE 'SET LOCAL ROLE anon';
  IF has_function_privilege('anon','public.claim_pitch_analysis_rate_limit()','EXECUTE') OR has_function_privilege('anon','public.compute_startup_health_score(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Anonymous function access is not blocked'; END IF;
  EXECUTE 'RESET ROLE';
  BEGIN
    INSERT INTO auth.users (id,instance_id,aud,role,email,raw_user_meta_data,created_at,updated_at) VALUES
      (new_id,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',new_id::text || '@example.invalid','{"role":"investor","full_name":"Synthetic migration regression"}'::jsonb,now(),now());
    IF (SELECT role FROM public.users WHERE id=new_id) IS DISTINCT FROM 'investor'::public.user_role THEN RAISE EXCEPTION 'Signup trigger failed'; END IF;
    RAISE no_data_found;
  EXCEPTION WHEN no_data_found THEN NULL;
  END;
END; $test$;
