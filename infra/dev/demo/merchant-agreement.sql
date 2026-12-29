-- Synthetic owner consent. Replay preserves any consent already recorded.
DO $$
DECLARE shop bigint; version uuid:='00000000-0000-4000-8000-00000000d101';
BEGIN
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 IF EXISTS(SELECT FROM finance.store_agreement_versions WHERE id=version AND store_id=shop) THEN RETURN; END IF;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,
  collector,payment_mode,rounding,effective,scope)
 VALUES(version,shop,'YER',500,'order_total','platform','wallet','truncate_minor',
  tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
END;
$$;
