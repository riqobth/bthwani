-- Synthetic Store pickup choice. Preserve any existing agreement on replay.
DO $$
DECLARE shop bigint; merchant uuid; version uuid:='00000000-0000-4000-8000-00000000d697';
BEGIN
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 IF EXISTS(SELECT FROM finance.agreement_activations WHERE store_id=shop AND currency='YER') THEN RETURN; END IF;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,
  collector,payment_mode,rounding,effective,scope)
 VALUES(version,shop,'YER',500,'order_total','store','choice','truncate_minor',
  tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview') ON CONFLICT(id) DO NOTHING;
 IF finance.consent_merchant_agreement_version(merchant,shop,version) IS NULL THEN
  RAISE EXCEPTION 'Synthetic pickup choice consent failed';
 END IF;
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,1,5,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,5,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
END;
$$;
