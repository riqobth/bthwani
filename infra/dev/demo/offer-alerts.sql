-- Dedicated synthetic Offer for price and restock alert verification.
DO $$
DECLARE merchant uuid; reviewer uuid; shop bigint; category bigint; product jsonb; offer jsonb;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO STRICT category FROM catalog.product_categories WHERE name_ar='تصنيف مخبز التجربة' AND active;
 product:=catalog.create_categorized_public_product(reviewer,'00000000-0000-4000-8000-00000000d098',
  category,'منتج تنبيه تجريبي','','قطعة','{}','');
 IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic alert product failed'; END IF;
 offer:=catalog.create_catalogue_offer(merchant,shop,(product->>'variantId')::bigint,
  '00000000-0000-4000-8000-00000000d099','قطعة',1000,'YER',5,true);
 IF jsonb_typeof(offer) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic alert Offer failed'; END IF;
END;
$$;
