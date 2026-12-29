-- Prepare a private catalogue identity for direct image upload. Replay preserves edits.
DO $$
DECLARE merchant uuid; reviewer uuid; shop bigint; category bigint; proposal jsonb; public_product jsonb;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO STRICT category FROM catalog.product_categories WHERE name_ar='تصنيف مخبز التجربة' AND active;
 proposal:=catalog.submit_categorized_proposal(merchant,shop,
  '00000000-0000-4000-8000-00000000d096','store','منتج صورة تجريبي','','قطعة','{}','',category);
 IF jsonb_typeof(proposal) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic private proposal failed'; END IF;
 IF proposal->>'state'='pending' THEN
  proposal:=catalog.resolve_proposal(reviewer,(proposal->>'id')::bigint,'create',0,'');
 END IF;
 IF proposal->>'state' IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'Synthetic private identity unavailable'; END IF;
 public_product:=catalog.create_categorized_public_product(reviewer,
  '00000000-0000-4000-8000-00000000d097',category,'منتج صورة عام تجريبي','','قطعة','{}','');
 IF jsonb_typeof(public_product) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic public identity unavailable'; END IF;
END;
$$;
