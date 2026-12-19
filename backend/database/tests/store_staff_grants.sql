\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89961),(89962),(89963);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89961000-0000-4000-8000-000000000001',89961),
 ('89962000-0000-4000-8000-000000000001',89962),
 ('89963000-0000-4000-8000-000000000001',89963);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89961,89961,'active'),(89962,89962,'active');
DO $$
DECLARE
 owner_id uuid:='89961000-0000-4000-8000-000000000001';
 other_id uuid:='89962000-0000-4000-8000-000000000001';
 staff_id uuid:='89963000-0000-4000-8000-000000000001';
 target bigint;
 g1 jsonb;
 g2 jsonb;
 g3 jsonb;
BEGIN
 target:=merchants.create_draft(owner_id,'89961000-0000-4000-8000-000000000002','متجر الموظفين');
 EXECUTE 'SET LOCAL ROLE scope_runtime';

 -- Non-owner cannot list/grant/revoke
 ASSERT identity.list_store_staff(other_id,target) IS NULL;
 ASSERT identity.grant_store_staff(other_id,target,89963,'orders') IS NULL;
 ASSERT identity.revoke_store_staff(other_id,target,89963,1) IS NULL;

 -- Self-grant and invalid role/person rejected
 BEGIN
  PERFORM identity.grant_store_staff(owner_id,target,89961,'manager');
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM identity.grant_store_staff(owner_id,target,89963,'owner');
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM identity.grant_store_staff(owner_id,target,999999,'orders');
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;

 -- Grant and update role
 g1:=identity.grant_store_staff(owner_id,target,89963,'orders');
 ASSERT (g1->>'personId')::bigint=89963 AND g1->>'role'='orders' AND (g1->>'active')::boolean=true AND (g1->>'revision')::bigint=1;
 ASSERT (identity.store_staff_capabilities(staff_id,target)->>'kind')='staff';
 ASSERT (identity.store_staff_capabilities(staff_id,target)->>'role')='orders';
 -- Staff does NOT escalate to owner capabilities
 ASSERT identity.list_store_staff(staff_id,target) IS NULL;
 ASSERT identity.grant_store_staff(staff_id,target,89962,'orders') IS NULL;

 g2:=identity.grant_store_staff(owner_id,target,89963,'manager');
 ASSERT g2->>'role'='manager' AND (g2->>'revision')::bigint=2;
 ASSERT (identity.store_staff_capabilities(owner_id,target)->>'kind')='owner';

 -- Stale revision rejected
 BEGIN
  PERFORM identity.revoke_store_staff(owner_id,target,89963,1);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;

 g3:=identity.revoke_store_staff(owner_id,target,89963,2);
 ASSERT (g3->>'active')::boolean=false AND (g3->>'revision')::bigint=3 AND g3->>'revokedAt' IS NOT NULL;
 ASSERT identity.store_staff_capabilities(staff_id,target) IS NULL;
 ASSERT jsonb_array_length(identity.list_store_staff(owner_id,target))=1;
END;
$$;
ROLLBACK;
