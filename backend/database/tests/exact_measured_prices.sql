\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
DO $$ BEGIN
 ASSERT catalog.measured_price_minor(1200,250)=300;
 ASSERT catalog.measured_price_minor(0,250)=0;
 ASSERT catalog.measured_price_minor(100,333) IS NULL;
 ASSERT catalog.measured_price_minor(9007199254740991,1000)=9007199254740991;
 ASSERT catalog.measured_price_minor(9007199254740991,1001) IS NULL;
 ASSERT catalog.measured_price_minor(-1,1000) IS NULL;
 ASSERT catalog.measured_price_minor(1,-1) IS NULL;
 ASSERT catalog.measured_price_minor(NULL,1000) IS NULL;
 ASSERT NOT has_function_privilege('scope_runtime','catalog.measured_price_minor(bigint,bigint)','EXECUTE');
END $$;
ROLLBACK;
