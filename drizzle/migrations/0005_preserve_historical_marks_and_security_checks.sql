CREATE OR REPLACE FUNCTION public.keep_mark_academic_year() RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
 IF NEW.academic_year IS DISTINCT FROM OLD.academic_year THEN RAISE EXCEPTION 'Historical marks cannot be moved to a different academic year. Select their original year to edit them.'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER preserve_mark_academic_year BEFORE UPDATE ON public.marks FOR EACH ROW EXECUTE FUNCTION public.keep_mark_academic_year();

DO $$
DECLARE
  sid uuid; code text := 'BH-SECURITY-' || gen_random_uuid()::text;
  check_result record; n int; original_time timestamptz;
BEGIN
  BEGIN
    INSERT INTO public.students(student_code,full_name,gender,grade,section,academic_year)
    VALUES(code,'Temporary security regression fixture','M',9,'TEST','2019 E.C.') RETURNING id INTO sid;
    UPDATE public.student_logins SET password = 'TESTONLY', failed_attempts=0, locked_until=NULL WHERE student_id=sid;
    FOR n IN 1..4 LOOP
      SELECT * INTO check_result FROM public.check_student_login(code,'WRONG');
      IF check_result.authorized OR check_result.locked_until IS NOT NULL THEN RAISE EXCEPTION 'Locked before five failures'; END IF;
    END LOOP;
    original_time := clock_timestamp();
    SELECT * INTO check_result FROM public.check_student_login(code,'WRONG');
    IF check_result.authorized OR check_result.locked_until IS NULL OR check_result.locked_until < original_time + interval '15 minutes' OR check_result.locked_until > clock_timestamp() + interval '15 minutes' THEN RAISE EXCEPTION 'Fifth failure did not start a fifteen-minute lockout'; END IF;
    SELECT * INTO check_result FROM public.check_student_login(code,'TESTONLY');
    IF check_result.authorized OR check_result.student_id IS NOT NULL THEN RAISE EXCEPTION 'Correct password bypassed lockout'; END IF;
    SELECT locked_until INTO original_time FROM public.student_logins WHERE student_id=sid;
    PERFORM public.check_student_login(code,'WRONG');
    IF (SELECT locked_until FROM public.student_logins WHERE student_id=sid) <> original_time THEN RAISE EXCEPTION 'Locked attempts extended expiry'; END IF;
    UPDATE public.student_logins SET locked_until=clock_timestamp()-interval '1 second' WHERE student_id=sid;
    SELECT * INTO check_result FROM public.check_student_login(code,'TESTONLY');
    IF NOT check_result.authorized OR check_result.student_id <> sid OR (SELECT failed_attempts FROM public.student_logins WHERE student_id=sid) <> 0 THEN RAISE EXCEPTION 'Expired lock did not reset on successful login'; END IF;
    PERFORM public.check_student_login(code,'WRONG');
    PERFORM public.check_student_login(code,'TESTONLY');
    IF (SELECT failed_attempts FROM public.student_logins WHERE student_id=sid) <> 0 THEN RAISE EXCEPTION 'Successful login did not clear failures'; END IF;
    IF has_function_privilege('anon','public.check_student_login(text,text)','EXECUTE') OR has_function_privilege('authenticated','public.check_student_login(text,text)','EXECUTE') THEN RAISE EXCEPTION 'Private login check is publicly callable'; END IF;
    IF public.ethiopian_academic_year('2027-09-11') <> '2019 E.C.' OR public.ethiopian_academic_year('2027-09-12') <> '2020 E.C.' THEN RAISE EXCEPTION 'Incorrect Ethiopian New Year boundary'; END IF;
    RAISE EXCEPTION USING ERRCODE='ZX001', MESSAGE='Regression checks passed; discard fixtures';
  EXCEPTION WHEN SQLSTATE 'ZX001' THEN
    RAISE NOTICE 'Student lockout and calendar regression checks passed; all fixtures rolled back';
  END;
END $$;