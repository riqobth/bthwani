-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_id bigint;
    current_draft merchants.store_drafts%ROWTYPE;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF decision='publish' AND NOT EXISTS(
      SELECT FROM merchants.store_drafts d JOIN merchants.discovery_categories c ON c.id=d.category_id AND c.active AND c.destination IN ('stores','reservations')
      WHERE d.store_id=target FOR SHARE OF c
    ) THEN RETURN -1; END IF;

    IF decision NOT IN ('publish', 'return_to_draft') OR (decision = 'return_to_draft' AND btrim(note) = '') THEN
        RETURN -1;
    END IF;

    SELECT d.* INTO current_draft
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target
    FOR UPDATE OF d;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_draft.revision <> expected THEN
        IF current_draft.revision - 1 = expected AND
           ((decision = 'publish' AND current_draft.stage = 'published') OR
            (decision = 'return_to_draft' AND current_draft.stage = 'draft')) AND
           current_draft.review_note = note
        THEN
            RETURN current_draft.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_draft.stage <> 'submitted' THEN
        RETURN -1;
    END IF;

    IF decision = 'publish' THEN
        UPDATE merchants.store_drafts
        SET stage = 'published', published_at = now(), review_note = note, revision = revision + 1
        WHERE store_id = target;
    ELSE
        UPDATE merchants.store_drafts
        SET stage = 'draft', published_at = NULL, review_note = note, revision = revision + 1
        WHERE store_id = target;
    END IF;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE current_profile merchants.owner_drafts%ROWTYPE; category_active boolean;
BEGIN
 IF new_stage IS NULL OR new_stage NOT IN ('draft','submitted') OR
  (new_stage='submitted' AND (category IS NULL OR coalesce(btrim(new_city),'')='' OR coalesce(btrim(new_address),'')=''))
 THEN RETURN -1; END IF;
 IF NOT EXISTS(SELECT FROM merchants.owner_drafts WHERE provider_subject=subject AND id=target) THEN RETURN 0; END IF;
 IF category IS NOT NULL THEN
  SELECT active INTO category_active FROM merchants.discovery_categories WHERE id=category AND destination IN ('stores','reservations') FOR SHARE;
  IF NOT FOUND THEN RETURN -1; END IF;
 END IF;
 SELECT * INTO current_profile FROM merchants.owner_drafts WHERE provider_subject=subject AND id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF expected IS NULL OR current_profile.revision<>expected THEN
  IF current_profile.revision-1=expected AND
   (current_profile.name,current_profile.city,current_profile.address,current_profile.category_id,current_profile.stage)
    IS NOT DISTINCT FROM (display_name,new_city,new_address,category,new_stage)
  THEN RETURN current_profile.revision; END IF;
  RETURN -1;
 END IF;
 IF category IS NOT NULL AND category_active IS DISTINCT FROM true AND
  (new_stage='submitted' OR current_profile.category_id IS DISTINCT FROM category) THEN RETURN -1; END IF;
 IF current_profile.stage='published' OR
  (current_profile.stage='submitted' AND (new_stage<>'draft' OR
   (current_profile.name,current_profile.city,current_profile.address,current_profile.category_id)
    IS DISTINCT FROM (display_name,new_city,new_address,category))) THEN RETURN -1; END IF;
 UPDATE merchants.stores SET name=display_name WHERE id=target;
 UPDATE merchants.store_drafts SET city=new_city,address=new_address,category_id=category,
  stage=new_stage,review_note='',revision=revision+1 WHERE store_id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) TO scope_runtime;

-- Shopping discovery excludes booking-only Stores. The publication view
-- remains shared by booking and other Store-owned capabilities.
CREATE OR REPLACE VIEW merchants.discoverable_stores AS
 SELECT p.id,p.name,p.city,p.address,p.activity,p.accepting_orders,p.pause_reason,
 p.pickup_enabled,p.delivery_enabled,p.schedule_enabled,p.open_now,p.time_zone,
 p.weekly_hours,p.service_areas,p.store_delivery_enabled,p.platform_delivery_enabled,p.category_id
 FROM merchants.published_stores p
 JOIN merchants.store_drafts d ON d.store_id=p.id
 LEFT JOIN merchants.discovery_categories c ON c.id=d.category_id
 WHERE d.marketplace_consent IS TRUE AND (d.category_id IS NULL OR c.destination='stores');

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE d merchants.store_drafts%ROWTYPE; c merchants.discovery_categories%ROWTYPE;
BEGIN
 IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
 SELECT * INTO c FROM merchants.discovery_categories WHERE id=category AND active AND destination='stores' FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO d FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR d.revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM merchants.discovery_categories WHERE id=d.category_id AND destination='reservations') THEN RETURN '409'::jsonb; END IF;
 IF d.category_id IS NOT DISTINCT FROM category THEN RETURN jsonb_build_object('revision',d.revision::text); END IF;
 UPDATE merchants.store_drafts SET category_id=category,revision=revision+1 WHERE store_id=target;
 INSERT INTO merchants.discovery_category_events(category_id,actor,store_id,previous,current_value)
 VALUES(category,subject,target,jsonb_build_object('categoryId',d.category_id),jsonb_build_object('categoryId',category));
 RETURN jsonb_build_object('revision',(d.revision+1)::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
  WHERE l.provider_subject=subject AND o.state='active') THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.store_id,'name',x.name,'categoryId',x.category_id,
  'revision',x.revision::text) ORDER BY x.store_id) FROM
  (SELECT d.store_id,s.name,d.category_id,d.revision FROM merchants.store_drafts d JOIN merchants.stores s ON s.id=d.store_id
   WHERE NOT EXISTS(SELECT FROM merchants.discovery_categories c WHERE c.id=d.category_id AND c.destination='reservations') AND d.store_id>after_id ORDER BY d.store_id LIMIT 100) x),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) TO scope_runtime;

-- The Store publication is shared. Shopping operations require the shopping
-- activity independently of marketplace visibility.
-- +goose StatementBegin
CREATE FUNCTION merchants.store_shopping_enabled(target bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM merchants.store_drafts d LEFT JOIN merchants.discovery_categories c ON c.id=d.category_id
  WHERE d.store_id=target AND d.stage='published' AND (d.category_id IS NULL OR c.destination='stores'));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_shopping_enabled(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_shopping_enabled(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.require_store_order_eligibility(store_id bigint) RETURNS void
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE current_state text;
BEGIN
 PERFORM 1 FROM merchants.store_drafts d WHERE d.store_id=require_store_order_eligibility.store_id FOR SHARE;
 PERFORM 1 FROM merchants.discovery_categories c JOIN merchants.store_drafts d ON d.category_id=c.id
  WHERE d.store_id=require_store_order_eligibility.store_id FOR SHARE OF c;
 IF NOT merchants.store_shopping_enabled(store_id) THEN RAISE EXCEPTION 'Shopping is unavailable' USING ERRCODE='BS001'; END IF;
 PERFORM merchants.lock_store_suspension(store_id,true);
 SELECT d.state INTO current_state FROM merchants.store_suspension_decisions d
 WHERE d.store_id=require_store_order_eligibility.store_id ORDER BY d.revision DESC LIMIT 1;
 IF current_state='suspended' THEN RAISE EXCEPTION 'Store suspended' USING ERRCODE='BS001'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.require_store_order_eligibility(store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.require_store_order_eligibility(store_id bigint) TO scope_runtime;

