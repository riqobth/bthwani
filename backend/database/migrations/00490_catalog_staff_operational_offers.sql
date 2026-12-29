-- +goose Up
-- Only operational offer editing is delegated. Catalogue identity, Store ownership,
-- financial settings, imports and other owner-only capabilities retain their own checks.
-- +goose StatementBegin
CREATE FUNCTION catalog.operational_store_actor(subject uuid,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint;
BEGIN
 IF identity.lock_staff_epoch(target_store) IS NULL THEN RETURN NULL; END IF;
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 IF identity.current_staff_owner(target_store)=person THEN RETURN person; END IF;
 IF identity.authorized_store_staff(subject,target_store,'catalog')=person OR
    identity.authorized_store_staff(subject,target_store,'manager')=person THEN RETURN person; END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.operational_store_actor(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operational_store_actor(subject uuid,target_store bigint) TO scope_runtime;

CREATE VIEW catalog.operational_items AS
 SELECT * FROM catalog.owner_items
 UNION ALL
 SELECT l.provider_subject,o.id,o.store_id,o.title,o.unit,o.price_minor,o.currency,
  o.stock_qty,o.available,o.revision,o.variant_id
 FROM identity.staff_invitations i
 JOIN identity.staff_access a ON a.invitation_id=i.id AND a.revoked_at IS NULL AND a.expires_at>clock_timestamp()
 JOIN identity.staff_store_epochs e ON e.store_id=i.store_id AND e.generation=i.owner_generation
 JOIN identity.identity_links l ON l.person_id=i.person_id
 JOIN catalog.owner_items o ON o.store_id=i.store_id
 JOIN identity.identity_links owner_link ON owner_link.provider_subject=o.provider_subject AND owner_link.person_id=i.owner_id
 WHERE i.decision='accepted' AND i.role IN ('manager','catalog');
GRANT SELECT ON TABLE catalog.operational_items TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.update_item(subject uuid,target_store bigint,target_item bigint,expected bigint,item_price bigint,item_currency text,item_available boolean) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 DECLARE current_item catalog.store_items%ROWTYPE;
 BEGIN
  IF expected IS NULL OR expected<1 OR item_price IS NULL OR item_price NOT BETWEEN 0 AND 9007199254740991
   OR item_currency IS NULL OR item_currency !~ '^[A-Z]{3}$' OR item_available IS NULL THEN RETURN -1; END IF;
  IF catalog.operational_store_actor(subject,target_store) IS NULL THEN RETURN 0; END IF;
  SELECT i.* INTO current_item FROM catalog.store_items i
   WHERE i.store_id=target_store AND i.id=target_item AND NOT EXISTS
    (SELECT FROM inventory.variable_sale_units v WHERE v.stock_id=i.stock_id) FOR UPDATE;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF current_item.revision<>expected THEN
   IF current_item.revision=expected+1 AND
    (current_item.price_minor,current_item.currency,current_item.available)=(item_price,item_currency,item_available)
   THEN RETURN current_item.revision; END IF;
   RETURN -1;
  END IF;
  IF (current_item.price_minor,current_item.currency,current_item.available)=(item_price,item_currency,item_available)
  THEN RETURN current_item.revision; END IF;
  UPDATE catalog.store_items SET price_minor=item_price,currency=item_currency,available=item_available,
   revision=revision+1 WHERE id=target_item;
  RETURN expected+1;
 END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_item(subject uuid,target_store bigint,target_item bigint,expected bigint,item_price bigint,item_currency text,item_available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_item(subject uuid,target_store bigint,target_item bigint,expected bigint,item_price bigint,item_currency text,item_available boolean) TO scope_runtime;
