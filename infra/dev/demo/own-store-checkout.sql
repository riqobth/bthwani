-- Fund the synthetic Merchant owner as a Customer for own-Store checkout tests.
-- This is local-only test value and has no external payment-provider effects.
DO $$
DECLARE
    owner_subject uuid;
    operator_subject uuid;
    target_wallet uuid := '00000000-0000-4000-8000-00000000e100';
    target_transfer uuid := '00000000-0000-4000-8000-00000000e101';
    receipt jsonb;
BEGIN
    SELECT provider_subject INTO STRICT owner_subject
      FROM identity.identity_links WHERE person_id=1;
    SELECT l.provider_subject INTO STRICT operator_subject
      FROM identity.identity_links l
      JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
     WHERE l.person_id=5;

    IF EXISTS (
        SELECT FROM finance.synthetic_wallet_bindings
         WHERE provider='synthetic-a' AND wallet_ref=target_wallet
           AND (role<>'customer' OR person_id<>1 OR merchant_id IS NOT NULL)
    ) THEN
        RAISE EXCEPTION 'Conflicting own-Store checkout wallet';
    END IF;

    INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id)
    VALUES ('synthetic-a',target_wallet,'customer',1,NULL)
    ON CONFLICT DO NOTHING;

    IF NOT EXISTS (
        SELECT FROM finance.synthetic_wallet_bindings
         WHERE provider='synthetic-a' AND wallet_ref=target_wallet
           AND role='customer' AND person_id=1 AND merchant_id IS NULL
    ) THEN
        RAISE EXCEPTION 'Own-Store checkout wallet ownership did not persist';
    END IF;

    receipt := finance.reconcile_synthetic_topup(
        operator_subject,'synthetic-a',target_transfer,target_wallet,
        'confirmed','YER',10000,0,10000
    );
    IF receipt->>'status' IS DISTINCT FROM 'confirmed' THEN
        RAISE EXCEPTION 'Own-Store checkout synthetic funding failed';
    END IF;
END;
$$;
