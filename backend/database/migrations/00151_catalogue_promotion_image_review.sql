-- +goose Up
-- Expose the reviewed image fingerprints without exposing image bytes in proposal pages.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.proposal_json(target bigint) RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',p.id,'storeId',p.store_id,'storeName',s.name,'scope',p.scope,'title',p.title,
 'brand',p.brand,'label',p.label,'attributes',p.attributes,'gtin',p.gtin,'state',p.state,'note',p.note,
 'promotionVariants',p.promotion_snapshot->'variants',
 'promotionImages',CASE WHEN p.promotion_snapshot IS NULL THEN NULL ELSE
  (SELECT coalesce(jsonb_agg(jsonb_build_object('variantId',(im->>'id')::bigint,
    'digest',coalesce(im->>'digest','')) ORDER BY ord),'[]'::jsonb)
   FROM jsonb_array_elements(p.promotion_snapshot->'images') WITH ORDINALITY AS images(im,ord)) END,
 'variant',CASE WHEN p.variant_id IS NULL THEN NULL ELSE catalog.shared_variant_json(p.variant_id) END)
 FROM catalog.catalogue_proposals p JOIN merchants.stores s ON s.id=p.store_id WHERE p.id=target;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve reviewed catalogue history during forward recovery.
