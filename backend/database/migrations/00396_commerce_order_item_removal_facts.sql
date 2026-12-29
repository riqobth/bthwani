-- +goose Up
-- Checkout facts remain unchanged. Only an accepted, scoped proposal changes
-- the effective order projection.
CREATE TABLE commerce.order_item_removal_proposals (
 id uuid PRIMARY KEY CHECK(id<>'00000000-0000-0000-0000-000000000000'::uuid),
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 expected_revision bigint NOT NULL CHECK(expected_revision>0),
 merchant_person_id bigint NOT NULL REFERENCES identity.people(id),
 item_ids bigint[] NOT NULL CHECK(cardinality(item_ids)>0),
 reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 240),
 quote jsonb NOT NULL CHECK(jsonb_typeof(quote)='object'
   AND jsonb_typeof(quote->'newTotalMinor')='number'
   AND jsonb_typeof(quote->'subtotalMinor')='number'
   AND jsonb_typeof(quote->'discountMinor')='number'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX order_item_removal_proposals_order ON commerce.order_item_removal_proposals(order_id,expected_revision);
CREATE TABLE commerce.order_item_removal_decisions (
 proposal_id uuid PRIMARY KEY REFERENCES commerce.order_item_removal_proposals(id),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 payer_person_id bigint NOT NULL REFERENCES identity.people(id),
 accepted boolean NOT NULL,
 result_revision bigint NOT NULL CHECK(result_revision>0),
 decided_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE VIEW commerce.effective_order_items AS
 SELECT i.* FROM commerce.order_items i
 WHERE NOT EXISTS (
  SELECT FROM commerce.order_item_removal_proposals p
  JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
  WHERE p.order_id=i.order_id AND i.item_id=ANY(p.item_ids)
 );

CREATE VIEW commerce.effective_order_economics AS
 SELECT o.id AS order_id,o.currency,o.revision,
  coalesce((a.quote->>'newTotalMinor')::bigint,o.total_minor) AS total_minor,
  coalesce((a.quote->>'subtotalMinor')::bigint,
    (SELECT coalesce(sum(i.line_total_minor),0)::bigint FROM commerce.order_items i WHERE i.order_id=o.id)) AS subtotal_minor,
  coalesce((a.quote->>'discountMinor')::bigint,
    (SELECT r.discount_minor FROM promotions.order_redemptions r WHERE r.order_id=o.id),0) AS discount_minor
 FROM commerce.orders o
 LEFT JOIN LATERAL (
  SELECT p.quote FROM commerce.order_item_removal_proposals p
  JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
  WHERE p.order_id=o.id ORDER BY d.result_revision DESC LIMIT 1
 ) a ON true;

-- +goose StatementBegin
CREATE FUNCTION commerce.keep_order_item_removal_evidence() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Order item removal evidence is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.keep_order_item_removal_evidence() FROM PUBLIC;
