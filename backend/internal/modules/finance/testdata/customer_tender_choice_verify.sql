-- A choice agreement permits each tender. Existing agreements remain exclusive.
DO $$
DECLARE agreement text; tender text;
BEGIN
 FOREACH agreement IN ARRAY ARRAY['wallet','cash','mixed','choice'] LOOP
  FOREACH tender IN ARRAY ARRAY['wallet','cash','mixed'] LOOP
   IF finance.agreement_allows_tender(agreement,tender) IS DISTINCT FROM
      (agreement='choice' OR agreement=tender) THEN
    RAISE EXCEPTION 'Incorrect tender permission for % / %',agreement,tender;
   END IF;
  END LOOP;
  IF finance.agreement_allows_tender(agreement,NULL) OR
     finance.agreement_allows_tender(agreement,'unknown') THEN
   RAISE EXCEPTION 'Unknown tender permitted';
  END IF;
 END LOOP;
 IF finance.agreement_allows_tender(NULL,'wallet') OR finance.agreement_allows_tender('unknown','cash') THEN
  RAISE EXCEPTION 'Unknown agreement permitted';
 END IF;
END;
$$;
