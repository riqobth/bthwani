-- +goose Up

CREATE OR REPLACE VIEW commerce.customer_order_items AS
 SELECT l.provider_subject,
    oi.order_id,
    oi.item_id,
    oi.title,
    oi.unit,
    oi.unit_price_minor,
    oi.quantity,
    oi.line_total_minor,
        CASE
            WHEN (m.item_id IS NOT NULL) THEN jsonb_build_object('kind', m.kind, 'baseAmount', m.base_amount)
            ELSE NULL::jsonb
        END AS pack_measurement,
        CASE
            WHEN (mq.item_id IS NOT NULL) THEN jsonb_build_object('kind', mq.kind, 'baseUnit',
            CASE mq.kind
                WHEN 'mass'::text THEN 'غ'::text
                WHEN 'volume'::text THEN 'مل'::text
                WHEN 'length'::text THEN 'مم'::text
                ELSE NULL::text
            END, 'requestedBase', mq.requested_base, 'basisBase', mq.basis_base, 'rateMinor', mq.rate_minor, 'currency', mq.currency, 'offerRevision', (mq.offer_revision)::text, 'amountMinor', mq.amount_minor)
            ELSE NULL::jsonb
        END AS measured_quantity,
    (SELECT CASE WHEN n.bound THEN n.notes->oi.item_id::text->>'text' END
       FROM commerce.order_preparation_notes n WHERE n.order_id=oi.order_id) AS preparation_note
   FROM ((((commerce.effective_order_items oi
     JOIN commerce.orders o ON ((o.id = oi.order_id)))
     JOIN identity.identity_links l ON ((l.person_id = o.customer_person_id)))
     LEFT JOIN commerce.order_pack_measurements m ON (((m.order_id = oi.order_id) AND (m.item_id = oi.item_id))))
     LEFT JOIN commerce.order_measured_quantities mq ON (((mq.order_id = oi.order_id) AND (mq.item_id = oi.item_id))));

CREATE OR REPLACE VIEW commerce.store_order_items AS
 SELECT l.provider_subject,
    oi.order_id,
    o.store_id,
    oi.item_id,
    oi.title,
    oi.unit,
    oi.unit_price_minor,
    oi.quantity,
    oi.line_total_minor,
        CASE
            WHEN (m.item_id IS NOT NULL) THEN jsonb_build_object('kind', m.kind, 'baseAmount', m.base_amount)
            ELSE NULL::jsonb
        END AS pack_measurement,
        CASE
            WHEN (mq.item_id IS NOT NULL) THEN jsonb_build_object('kind', mq.kind, 'baseUnit',
            CASE mq.kind
                WHEN 'mass'::text THEN 'غ'::text
                WHEN 'volume'::text THEN 'مل'::text
                WHEN 'length'::text THEN 'مم'::text
                ELSE NULL::text
            END, 'requestedBase', mq.requested_base, 'basisBase', mq.basis_base, 'rateMinor', mq.rate_minor, 'currency', mq.currency, 'offerRevision', (mq.offer_revision)::text, 'amountMinor', mq.amount_minor)
            ELSE NULL::jsonb
        END AS measured_quantity,
    (SELECT CASE WHEN n.bound THEN n.notes->oi.item_id::text->>'text' END
       FROM commerce.order_preparation_notes n WHERE n.order_id=oi.order_id) AS preparation_note
   FROM (((((((commerce.effective_order_items oi
     JOIN commerce.orders o ON ((o.id = oi.order_id)))
     JOIN merchants.store_owners so ON ((so.store_id = o.store_id)))
     JOIN merchants.merchants merchant ON (((merchant.id = so.merchant_id) AND (merchant.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = merchant.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = o.store_id) AND (g.person_id = merchant.person_id) AND (g.revoked_at IS NULL))))
     LEFT JOIN commerce.order_pack_measurements m ON (((m.order_id = oi.order_id) AND (m.item_id = oi.item_id))))
     LEFT JOIN commerce.order_measured_quantities mq ON (((mq.order_id = oi.order_id) AND (mq.item_id = oi.item_id))));
