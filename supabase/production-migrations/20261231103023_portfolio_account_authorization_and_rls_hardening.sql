
-- StartupMinds: repair policy enforcement and account authorization.
-- Existing policies are preserved unless replaced with narrower, explicit rules.
SET LOCAL lock_timeout = '5s';
ALTER TABLE public.crm_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.custom_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_room_access_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deal_room_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deal_room_milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.follows ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.login_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pitch_status_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pitch_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reputation_scores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.startup_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.badges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_badges ENABLE ROW LEVEL SECURITY;
ALTER POLICY login_history_insert ON public.login_history TO authenticated WITH CHECK (user_id = auth.uid());
ALTER POLICY pitch_status_logs_insert ON public.pitch_status_logs TO authenticated WITH CHECK (changed_by = auth.uid() AND public.is_admin(auth.uid()));
CREATE POLICY startup_members_read ON public.startup_members FOR SELECT TO authenticated USING (
  user_id = auth.uid() OR public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.startups s WHERE s.id = startup_id AND s.founder_id = auth.uid())
);
CREATE POLICY startup_members_manage ON public.startup_members FOR ALL TO authenticated USING (
  public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.startups s WHERE s.id = startup_id AND s.founder_id = auth.uid())
) WITH CHECK (
  public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.startups s WHERE s.id = startup_id AND s.founder_id = auth.uid())
);
CREATE POLICY badges_catalog_read ON public.badges FOR SELECT TO anon, authenticated USING (is_active);
CREATE POLICY badges_admin_manage ON public.badges FOR ALL TO authenticated USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));
CREATE POLICY own_awarded_badges_read ON public.user_badges FOR SELECT TO authenticated USING (user_id = auth.uid() OR public.is_admin(auth.uid()));
CREATE POLICY awarded_badges_admin_manage ON public.user_badges FOR ALL TO authenticated USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));
-- Keep trusted service access; clients can no longer insert or truncate profile records directly.
REVOKE INSERT, DELETE, TRUNCATE ON public.users FROM anon, authenticated;
DROP POLICY users_insert_own ON public.users;
ALTER POLICY users_select_own ON public.users TO authenticated USING (auth.uid() = id OR public.is_admin(auth.uid()));
ALTER POLICY users_update_own ON public.users TO authenticated USING (auth.uid() = id OR public.is_admin(auth.uid())) WITH CHECK (auth.uid() = id OR public.is_admin(auth.uid()));
-- Account role helpers are scoped to the authenticated caller. A role claim alone is not trusted.
CREATE OR REPLACE FUNCTION public.is_admin(user_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$ SELECT COALESCE($1 = auth.uid() AND EXISTS (SELECT 1 FROM public.users u WHERE u.id = $1 AND u.is_active AND u.role IN ('sub_admin','super_admin')), false); $fn$;
CREATE OR REPLACE FUNCTION public.is_super_admin(user_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$ SELECT COALESCE($1 = auth.uid() AND EXISTS (SELECT 1 FROM public.users u WHERE u.id = $1 AND u.is_active AND u.role = 'super_admin'), false); $fn$;
CREATE OR REPLACE FUNCTION public.get_user_role(user_id uuid) RETURNS public.user_role
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$ SELECT u.role FROM public.users u WHERE u.id = $1 AND ($1 = auth.uid() OR public.is_admin(auth.uid())); $fn$;
CREATE OR REPLACE FUNCTION public.is_verified_investor(user_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$ SELECT COALESCE($1 = auth.uid() AND EXISTS (SELECT 1 FROM public.investors i JOIN public.users u ON u.id=i.user_id WHERE i.user_id=$1 AND i.is_verified AND u.is_active AND u.role='investor'), false); $fn$;
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  user_role_val public.user_role;
BEGIN
  user_role_val := CASE WHEN NEW.raw_user_meta_data->>'role' = 'investor' THEN 'investor'::public.user_role ELSE 'founder'::public.user_role END;

  INSERT INTO public.users (id, email, full_name, avatar_url, role)
  VALUES (
    NEW.id,
    NEW.email,
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.raw_user_meta_data->>'avatar_url',
    user_role_val
  )
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.notification_preferences (user_id)
  VALUES (NEW.id)
  ON CONFLICT (user_id) DO NOTHING;

  INSERT INTO public.reputation_scores (user_id)
  VALUES (NEW.id)
  ON CONFLICT (user_id) DO NOTHING;

  INSERT INTO public.audit_logs (actor_id, action, entity_type, entity_id)
  VALUES (NEW.id, 'user_registered', 'user', NEW.id);

  RETURN NEW;
END;
$function$;

-- Prevent client self-escalation and protect server-managed account fields.
CREATE FUNCTION public.guard_user_profile_update() RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $fn$
DECLARE permitted text[];
BEGIN
  IF current_user NOT IN ('anon','authenticated') THEN RETURN NEW; END IF;
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  permitted := ARRAY['updated_at'];
  IF OLD.id = auth.uid() THEN
    permitted := permitted || ARRAY['full_name','avatar_url','phone','bio','linkedin_url','twitter_url','website_url','location','timezone'];
  ELSIF public.is_super_admin(auth.uid()) THEN
    permitted := permitted || ARRAY['role','is_active','is_verified'];
  ELSIF public.is_admin(auth.uid()) AND OLD.role NOT IN ('sub_admin','super_admin') THEN
    permitted := permitted || ARRAY['is_verified'];
  ELSE
    RAISE EXCEPTION 'Profile update is not authorized' USING ERRCODE='42501';
  END IF;
  IF (to_jsonb(NEW) - permitted) IS DISTINCT FROM (to_jsonb(OLD) - permitted) THEN
    RAISE EXCEPTION 'Restricted account fields cannot be updated' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END; $fn$;
CREATE TRIGGER guard_users_update BEFORE UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.guard_user_profile_update();
REVOKE EXECUTE ON FUNCTION public.guard_user_profile_update() FROM PUBLIC, anon, authenticated;
-- Stop client-created investor verification or changes to KYC state.
CREATE FUNCTION public.guard_investor_verification() RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $fn$
BEGIN
  IF current_user NOT IN ('anon','authenticated') OR public.is_admin(auth.uid()) THEN RETURN NEW; END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.is_verified OR NEW.kyc_status NOT IN ('pending') OR NEW.reputation_score <> 0 THEN RAISE EXCEPTION 'Investor verification is managed by the server' USING ERRCODE='42501'; END IF;
  ELSIF NEW.is_verified IS DISTINCT FROM OLD.is_verified OR NEW.kyc_status IS DISTINCT FROM OLD.kyc_status OR NEW.reputation_score IS DISTINCT FROM OLD.reputation_score OR NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    RAISE EXCEPTION 'Investor verification is managed by the server' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END; $fn$;
CREATE TRIGGER guard_investors_verification BEFORE INSERT OR UPDATE ON public.investors FOR EACH ROW EXECUTE FUNCTION public.guard_investor_verification();
REVOKE EXECUTE ON FUNCTION public.guard_investor_verification() FROM PUBLIC, anon, authenticated;

-- Constrain new records to legitimate participants and initial review state.
ALTER POLICY deal_rooms_insert ON public.deal_rooms TO authenticated WITH CHECK (
  EXISTS (SELECT 1 FROM public.startups s WHERE s.id=deal_rooms.startup_id AND s.founder_id=auth.uid()) OR
  EXISTS (SELECT 1 FROM public.investors i WHERE i.id=deal_rooms.investor_id AND i.user_id=auth.uid()) OR public.is_admin(auth.uid())
);
ALTER POLICY kyc_insert ON public.kyc_documents TO authenticated WITH CHECK (
  status='pending' AND reviewer_id IS NULL AND reviewed_at IS NULL AND reviewer_notes IS NULL
  AND EXISTS (SELECT 1 FROM public.investors i WHERE i.id=kyc_documents.investor_id AND i.user_id=auth.uid())
);
ALTER POLICY data_room_docs_insert ON public.data_room_documents TO authenticated WITH CHECK (
  uploaded_by=auth.uid() AND EXISTS (SELECT 1 FROM public.data_rooms d JOIN public.startups s ON s.id=d.startup_id WHERE d.id=data_room_documents.data_room_id AND s.founder_id=auth.uid())
);
-- Regression assertions run in this migration's transaction. Any assertion failure aborts deployment.
DO $test$
DECLARE founder_id uuid; admin_id uuid; other_count integer; my_count integer; blocked boolean := false; new_id uuid := gen_random_uuid();
BEGIN
  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relkind='r' AND NOT c.relrowsecurity) THEN RAISE EXCEPTION 'Public tables still have RLS disabled'; END IF;
  SELECT id INTO founder_id FROM public.users WHERE role='founder' AND is_active LIMIT 1;
  SELECT id INTO admin_id FROM public.users WHERE role='super_admin' AND is_active LIMIT 1;
  IF founder_id IS NULL OR admin_id IS NULL THEN RAISE EXCEPTION 'Missing regression reference accounts'; END IF;
  -- Only a transaction-local test identity: no actual account is modified.
  PERFORM set_config('request.jwt.claim.sub', founder_id::text, true);
  PERFORM set_config('request.jwt.claim.role','authenticated',true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT count(*) INTO my_count FROM public.users WHERE id=auth.uid();
  SELECT count(*) INTO other_count FROM public.users WHERE id<>auth.uid();
  IF my_count <> 1 OR other_count <> 0 OR public.is_admin(auth.uid()) THEN RAISE EXCEPTION 'Ordinary account isolation failed'; END IF;
  BEGIN
    UPDATE public.users SET role='super_admin' WHERE id=auth.uid();
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'Privilege mutation was not rejected'; END IF;
  BEGIN
    UPDATE public.users SET full_name=full_name WHERE id=auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Own-profile update unexpectedly blocked'; END IF;
    RAISE no_data_found;
  EXCEPTION WHEN no_data_found THEN NULL; -- Roll back test write including trigger side effects.
  END;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claim.sub', admin_id::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  IF NOT public.is_super_admin(auth.uid()) OR (SELECT count(*) FROM public.users) < 2 THEN RAISE EXCEPTION 'Super-admin access failed'; END IF;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('request.jwt.claim.role','anon',true);
  EXECUTE 'SET LOCAL ROLE anon';
  IF (SELECT count(*) FROM public.users) <> 0 THEN RAISE EXCEPTION 'Anonymous profile read was not blocked'; END IF;
  IF (SELECT count(*) FROM public.startup_members) <> 0 OR (SELECT count(*) FROM public.login_history) <> 0 THEN RAISE EXCEPTION 'Anonymous access to private records was not blocked'; END IF;
  EXECUTE 'RESET ROLE';
  -- Exercise actual signup trigger with a synthetic row, then roll back the row and associated records.
  BEGIN
    INSERT INTO auth.users (id,instance_id,aud,role,email,raw_user_meta_data,created_at,updated_at) VALUES
      (new_id,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',new_id::text || '@example.invalid','{"role":"super_admin","full_name":"Synthetic migration regression"}'::jsonb,now(),now());
    IF (SELECT role FROM public.users WHERE id=new_id) IS DISTINCT FROM 'founder'::public.user_role THEN RAISE EXCEPTION 'Signup privilege escalation was not prevented'; END IF;
    RAISE no_data_found;
  EXCEPTION WHEN no_data_found THEN NULL;
  END;
END; $test$;
