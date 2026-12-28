-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION discovery.favorite_state(subject uuid, target bigint, desired boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; saved boolean;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF desired IS TRUE THEN
  IF NOT EXISTS(SELECT 1 FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
  INSERT INTO discovery.store_favorites(customer_id,store_id) VALUES(actor,target) ON CONFLICT DO NOTHING;
 ELSIF desired IS FALSE THEN
  DELETE FROM discovery.store_favorites WHERE customer_id=actor AND store_id=target;
 ELSE
  IF NOT EXISTS(SELECT 1 FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT EXISTS(SELECT 1 FROM discovery.store_favorites WHERE customer_id=actor AND store_id=target) INTO saved;
 RETURN jsonb_build_object('storeId',target,'saved',saved);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.favorite_state(subject uuid, target bigint, desired boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.favorite_state(subject uuid, target bigint, desired boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.offer_favorite_state(subject uuid, target bigint, desired boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; saved boolean;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF desired IS DISTINCT FROM false AND NOT EXISTS(SELECT FROM catalog.public_store_items WHERE id=target) THEN
  RETURN '404'::jsonb;
 END IF;
 IF desired IS TRUE THEN
  INSERT INTO discovery.offer_favorites(customer_id,item_id) VALUES(actor,target) ON CONFLICT DO NOTHING;
 ELSIF desired IS FALSE THEN
  DELETE FROM discovery.offer_favorites WHERE customer_id=actor AND item_id=target;
 END IF;
 SELECT EXISTS(SELECT FROM discovery.offer_favorites WHERE customer_id=actor AND item_id=target) INTO saved;
 RETURN jsonb_build_object('itemId',target,'saved',saved);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.offer_favorite_state(subject uuid, target bigint, desired boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.offer_favorite_state(subject uuid, target bigint, desired boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.popular_offers(target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(item_id ORDER BY orders_count DESC,item_id),'[]'::jsonb) INTO result
 FROM (
  SELECT i.item_id,count(*) AS orders_count FROM commerce.orders o
  JOIN commerce.order_items i ON i.order_id=o.id
  JOIN catalog.public_store_items p ON p.id=i.item_id AND p.store_id=target_store
  WHERE o.store_id=target_store AND o.status='completed' AND o.created_at>=now()-interval '30 days'
  GROUP BY i.item_id ORDER BY count(*) DESC,i.item_id LIMIT 50
 ) ranked;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.popular_offers(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.popular_offers(target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.select_favorites(subject uuid, before_id bigint, wanted bigint[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF wanted IS NOT NULL AND (before_id IS NOT NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50
  OR EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991)
  OR (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)) THEN
  RETURN '400'::jsonb;
 END IF;
 WITH page AS MATERIALIZED (
  SELECT f.store_id,s.name FROM discovery.store_favorites f JOIN merchants.published_stores s ON s.id=f.store_id
  WHERE f.customer_id=actor AND (before_id IS NULL OR f.store_id<before_id)
   AND (wanted IS NULL OR f.store_id=ANY(wanted)) ORDER BY f.store_id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object('storeId',store_id,'name',name) ORDER BY store_id DESC)
 FROM (SELECT * FROM page ORDER BY store_id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.select_favorites(subject uuid, before_id bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.select_favorites(subject uuid, before_id bigint, wanted bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.select_offer_favorites(subject uuid, before_id bigint, wanted bigint[], target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF wanted IS NOT NULL AND (before_id IS NOT NULL OR target_store IS NOT NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50
  OR EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991)
  OR (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)) THEN RETURN '400'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT f.item_id,p.store_id,p.title FROM discovery.offer_favorites f
  JOIN catalog.public_store_items p ON p.id=f.item_id
  WHERE f.customer_id=actor AND (before_id IS NULL OR f.item_id<before_id)
   AND (wanted IS NULL OR f.item_id=ANY(wanted)) AND (target_store IS NULL OR p.store_id=target_store)
  ORDER BY f.item_id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
  'itemId',item_id,'storeId',store_id,'title',title) ORDER BY item_id DESC)
  FROM (SELECT * FROM page ORDER BY item_id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.select_offer_favorites(subject uuid, before_id bigint, wanted bigint[], target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.select_offer_favorites(subject uuid, before_id bigint, wanted bigint[], target_store bigint) TO scope_runtime;
