-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.list_group_ready_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM fulfillment.lock_group_actor(subject,'group_assign');
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 WITH page AS (
  SELECT r.id,r.revision,r.product_url,r.options_text,r.quantity,d.service_area_name,
   row_number() OVER (ORDER BY r.id DESC) n
  FROM shopping.requests r JOIN shopping.delivery_destinations d ON d.request_id=r.id
  JOIN geography.service_areas a ON a.id=d.service_area_id AND a.city_id=d.city_id AND a.active
  JOIN geography.cities c ON c.id=d.city_id AND c.active
  JOIN shopping.hub_receipts h ON h.request_id=r.id
  JOIN shopping.confirmed_hub_purchases p ON p.id=h.purchase_attempt_id AND p.request_id=r.id
  WHERE r.state='received_hub' AND (before_id IS NULL OR r.id<before_id)
   AND EXISTS(SELECT FROM shopping.quotes q JOIN finance.shopping_quote_terms t ON t.quote_id=q.id
     WHERE q.request_id=r.id AND q.revision=r.accepted_quote_revision
       AND finance.shopping_paid(r.id,q.revision)=t.total_minor)
   AND NOT EXISTS (SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=r.id
    AND i.state IN ('offered','at_hub','release_pending','in_transit','return_pending'))
  ORDER BY r.id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'revision',revision,'productUrl',product_url,
  'optionsText',options_text,'quantity',quantity,'serviceArea',service_area_name) ORDER BY id DESC)
  FILTER (WHERE n<=50),'[]'::jsonb), CASE WHEN count(*)>50 THEN min(id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_group_ready_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_group_ready_requests(subject uuid, before_id bigint) TO scope_runtime;
