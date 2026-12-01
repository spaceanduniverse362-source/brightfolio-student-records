ALTER TABLE public.student_logins ADD COLUMN failed_attempts integer NOT NULL DEFAULT 0, ADD COLUMN locked_until timestamptz;
CREATE OR REPLACE FUNCTION public.check_student_login(_code text, _password text)
RETURNS TABLE(student_id uuid, authorized boolean, locked_until timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE rec public.student_logins%ROWTYPE; sid uuid; failures integer; until_time timestamptz;
BEGIN
  SELECT s.id INTO sid FROM public.students s WHERE upper(s.student_code) = upper(trim(_code)) AND s.status <> 'transferred' LIMIT 1;
  IF sid IS NULL THEN RETURN QUERY SELECT NULL::uuid, false, NULL::timestamptz; RETURN; END IF;
  SELECT l.* INTO rec FROM public.student_logins l WHERE l.student_id = sid FOR UPDATE;
  IF NOT FOUND THEN RETURN QUERY SELECT NULL::uuid, false, NULL::timestamptz; RETURN; END IF;
  IF rec.locked_until > clock_timestamp() THEN RETURN QUERY SELECT NULL::uuid, false, rec.locked_until; RETURN; END IF;
  failures := CASE WHEN rec.locked_until IS NOT NULL THEN 0 ELSE rec.failed_attempts END;
  IF upper(rec.password) = upper(trim(_password)) AND length(trim(_password)) > 0 THEN
    UPDATE public.student_logins l SET failed_attempts = 0, locked_until = NULL WHERE l.student_id = sid;
    RETURN QUERY SELECT sid, true, NULL::timestamptz; RETURN;
  END IF;
  failures := failures + 1;
  until_time := CASE WHEN failures >= 5 THEN clock_timestamp() + interval '15 minutes' ELSE NULL END;
  UPDATE public.student_logins l SET failed_attempts = failures, locked_until = until_time WHERE l.student_id = sid;
  RETURN QUERY SELECT NULL::uuid, false, until_time;
END $$;
REVOKE ALL ON FUNCTION public.check_student_login(text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_student_login(text,text) TO service_role;

ALTER TABLE public.school_settings ADD COLUMN automatic_academic_year boolean NOT NULL DEFAULT true;
CREATE OR REPLACE FUNCTION public.ethiopian_academic_year(_date date)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = public AS $$
  SELECT (extract(year from _date)::int - CASE WHEN _date >= make_date(extract(year from _date)::int, 9, CASE WHEN extract(year from _date)::int % 4 = 3 THEN 12 ELSE 11 END) THEN 7 ELSE 8 END)::text || ' E.C.'
$$;
REVOKE ALL ON FUNCTION public.ethiopian_academic_year(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ethiopian_academic_year(date) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.current_school_year()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT CASE WHEN automatic_academic_year THEN public.ethiopian_academic_year((now() AT TIME ZONE 'Africa/Addis_Ababa')::date) ELSE current_academic_year END FROM public.school_settings WHERE id = 1
$$;
REVOKE ALL ON FUNCTION public.current_school_year() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_school_year() TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.teacher_can_mark(_user_id uuid, _student_id uuid, _grade int, _semester int)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
 SELECT EXISTS (SELECT 1 FROM public.students s WHERE s.id = _student_id AND s.grade = _grade AND public.is_teacher_of(_user_id,s.grade,s.section)
 AND NOT EXISTS (SELECT 1 FROM public.result_submissions r WHERE r.grade=s.grade AND r.section=s.section AND r.semester=_semester AND r.academic_year=public.current_school_year() AND r.status IN ('submitted','approved')))
$$;
ALTER POLICY "Teachers add class marks" ON public.marks WITH CHECK (academic_year = public.current_school_year() AND public.teacher_can_mark(auth.uid(),student_id,grade,semester));
ALTER POLICY "Teachers edit class marks" ON public.marks USING (academic_year = public.current_school_year() AND public.teacher_can_mark(auth.uid(),student_id,grade,semester)) WITH CHECK (academic_year = public.current_school_year() AND public.teacher_can_mark(auth.uid(),student_id,grade,semester));
ALTER POLICY "Teachers delete class marks" ON public.marks USING (academic_year = public.current_school_year() AND public.teacher_can_mark(auth.uid(),student_id,grade,semester));