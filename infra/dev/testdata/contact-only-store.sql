-- Isolated market verification fixture. Never loaded by daily development.
-- A published contact-only profile is independent of ordering and market consent.
-- Preserve subsequent owner edits when the synthetic market is replayed.
DO $$
DECLARE merchant uuid; reviewer uuid; shop bigint; category_id bigint; consent_revision bigint; receipt jsonb;
BEGIN
 IF EXISTS(SELECT FROM merchants.store_drafts WHERE request_id='00000000-0000-4000-8000-00000000d031') THEN RETURN; END IF;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT id INTO STRICT category_id FROM merchants.discovery_categories
 WHERE name_ar='المقاضي والبقالة التجريبية' AND active;
 shop:=merchants.create_draft(merchant,'00000000-0000-4000-8000-00000000d031','متجر اختبار التواصل');
 IF shop<=0 OR merchants.save_categorized_draft(merchant,shop,1,'متجر اختبار التواصل',
  'مدينة تجريبية','شارع اختبار التواصل',category_id,'submitted')<>2
  OR merchants.review_submission(reviewer,shop,2,'publish','')<>3
 THEN RAISE EXCEPTION 'Synthetic contact-only profile publication failed'; END IF;
 SELECT d.consent_revision INTO STRICT consent_revision FROM merchants.store_drafts d WHERE d.store_id=shop;
 IF merchants.set_marketplace_consent(merchant,shop,consent_revision,true)<=0
 THEN RAISE EXCEPTION 'Synthetic contact-only market consent failed'; END IF;
 receipt:=merchants.set_store_business_contact(merchant,shop,
  '00000000-0000-4000-8000-00000000d032',0,true,'+12025550101','+12025550102');
 IF receipt->>'revision' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Synthetic public business contact failed'; END IF;
END;
$$;
