-- +goose Up
CREATE UNIQUE INDEX store_owner_business_identity ON merchants.store_owners(store_id,merchant_id);

CREATE TABLE merchants.store_business_versions (
 merchant_id bigint PRIMARY KEY REFERENCES merchants.merchants(id),
 revision bigint NOT NULL DEFAULT 0 CHECK (revision>=0)
);
CREATE TABLE merchants.store_business_groups (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 UNIQUE(id,merchant_id)
);
CREATE TABLE merchants.store_business_members (
 store_id bigint PRIMARY KEY,
 merchant_id bigint NOT NULL,
 group_id uuid NOT NULL,
 FOREIGN KEY(store_id,merchant_id) REFERENCES merchants.store_owners(store_id,merchant_id),
 FOREIGN KEY(group_id,merchant_id) REFERENCES merchants.store_business_groups(id,merchant_id)
);
CREATE INDEX store_business_members_group ON merchants.store_business_members(group_id);
CREATE TABLE merchants.store_business_commands (
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 request_id uuid NOT NULL,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 input jsonb NOT NULL,
 result_revision bigint NOT NULL,
 PRIMARY KEY(merchant_id,request_id)
);

-- +goose StatementBegin
CREATE FUNCTION merchants.store_business_links(subject uuid, target bigint, after_id bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE merchant bigint; person bigint; group_key uuid; revision bigint; candidates jsonb;
BEGIN
 IF target IS NULL OR target<1 OR after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT o.merchant_id,m.person_id INTO merchant,person FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=target AND g.revoked_at IS NULL
 WHERE o.store_id=target;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 SELECT group_id INTO group_key FROM merchants.store_business_members WHERE store_id=target;
 SELECT v.revision INTO revision FROM merchants.store_business_versions v WHERE v.merchant_id=merchant;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) ORDER BY id),'[]'::jsonb)
 INTO candidates FROM (
  SELECT s.id,s.name FROM merchants.published_stores s
  JOIN merchants.store_owners o ON o.store_id=s.id AND o.merchant_id=merchant
  JOIN identity.store_access_grants g ON g.person_id=person AND g.store_id=s.id AND g.revoked_at IS NULL
  LEFT JOIN merchants.store_business_members b ON b.store_id=s.id
  WHERE s.id<>target AND s.id>after_id AND (b.group_id IS NULL OR group_key IS NULL)
   AND EXISTS(SELECT FROM merchants.published_stores t WHERE t.id=target)
  ORDER BY s.id LIMIT 31
 ) page;
 RETURN jsonb_build_object('revision',coalesce(revision,0)::text,'linked',group_key IS NOT NULL,
  'published',EXISTS(SELECT FROM merchants.published_stores t WHERE t.id=target),
  'members',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'name',s.name) ORDER BY s.id)
    FROM merchants.store_business_members b JOIN merchants.stores s ON s.id=b.store_id
    JOIN identity.store_access_grants g ON g.store_id=s.id AND g.person_id=person AND g.revoked_at IS NULL
    WHERE b.group_id=group_key AND b.store_id<>target),'[]'::jsonb),
  'candidates',CASE WHEN jsonb_array_length(candidates)>30 THEN candidates-30 ELSE candidates END,
  'next',CASE WHEN jsonb_array_length(candidates)>30 THEN candidates->29->'id' ELSE NULL END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_business_links(subject uuid, target bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_business_links(subject uuid, target bigint, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.change_store_business_link(subject uuid, target bigint, other bigint, action text, expected bigint, request_key uuid) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE merchant bigint; person bigint; target_group uuid; other_group uuid; current_revision bigint;
 prior merchants.store_business_commands%ROWTYPE; payload jsonb; changed boolean:=false; locked integer;
BEGIN
 IF target IS NULL OR target<1 OR expected IS NULL OR expected<0 OR request_key IS NULL OR
  request_key='00000000-0000-0000-0000-000000000000'::uuid OR action IS NULL OR action NOT IN ('link','unlink') OR
  (action='link' AND (other IS NULL OR other<1 OR other=target)) OR (action='unlink' AND other IS NOT NULL)
 THEN RETURN -2; END IF;
 -- Match the ownership lock order used by Store settings. Grant and publication
 -- locks fence revocation and withdrawal until the change commits.
 PERFORM o.store_id FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target OR o.store_id=other
 ORDER BY o.store_id FOR UPDATE OF o FOR SHARE OF m,l,g;
 GET DIAGNOSTICS locked=ROW_COUNT;
 IF locked<>(CASE WHEN action='link' THEN 2 ELSE 1 END) THEN RETURN -4; END IF;
 SELECT o.merchant_id,m.person_id INTO merchant,person FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id WHERE o.store_id=target;
 IF action='link' AND NOT EXISTS(SELECT FROM merchants.store_owners WHERE store_id=other AND merchant_id=merchant)
 THEN RETURN -4; END IF;
 INSERT INTO merchants.store_business_versions(merchant_id) VALUES (merchant) ON CONFLICT DO NOTHING;
 SELECT v.revision INTO current_revision FROM merchants.store_business_versions v WHERE v.merchant_id=merchant FOR UPDATE;
 payload:=jsonb_build_object('target',target,'other',other,'action',action,'expected',expected);
 SELECT * INTO prior FROM merchants.store_business_commands c WHERE c.merchant_id=merchant AND c.request_id=request_key;
 IF FOUND THEN
  IF prior.actor_id<>person OR prior.input<>payload THEN RETURN -1; END IF;
  RETURN prior.result_revision;
 END IF;
 IF current_revision<>expected OR current_revision=9223372036854775807 THEN RETURN -1; END IF;
 IF action='link' THEN
  PERFORM d.store_id FROM merchants.store_drafts d WHERE d.store_id IN (target,other) AND d.stage='published'
  ORDER BY d.store_id FOR SHARE;
  GET DIAGNOSTICS locked=ROW_COUNT;
  IF locked<>2 THEN RETURN -1; END IF;
 END IF;

 SELECT group_id INTO target_group FROM merchants.store_business_members WHERE store_id=target;
 IF action='unlink' THEN
  IF target_group IS NOT NULL THEN
   DELETE FROM merchants.store_business_members WHERE store_id=target;
   DELETE FROM merchants.store_business_groups b WHERE b.id=target_group AND
    NOT EXISTS(SELECT FROM merchants.store_business_members x WHERE x.group_id=b.id);
   changed:=true;
  END IF;
 ELSE
  SELECT group_id INTO other_group FROM merchants.store_business_members WHERE store_id=other;
  IF target_group IS NOT NULL AND other_group IS NOT NULL AND target_group<>other_group THEN RETURN -1; END IF;
  IF target_group IS NULL OR other_group IS NULL THEN
   target_group:=coalesce(target_group,other_group);
   IF target_group IS NULL THEN
    INSERT INTO merchants.store_business_groups(merchant_id) VALUES(merchant) RETURNING id INTO target_group;
   END IF;
   IF (SELECT count(*) FROM merchants.store_business_members WHERE group_id=target_group)>=20 THEN RETURN -1; END IF;
   INSERT INTO merchants.store_business_members(store_id,merchant_id,group_id)
    VALUES(target,merchant,target_group),(other,merchant,target_group) ON CONFLICT(store_id) DO NOTHING;
   changed:=true;
  END IF;
 END IF;
 IF changed THEN
  UPDATE merchants.store_business_versions SET revision=revision+1 WHERE merchant_id=merchant RETURNING revision INTO current_revision;
 END IF;
 INSERT INTO merchants.store_business_commands(merchant_id,request_id,actor_id,input,result_revision)
 VALUES(merchant,request_key,person,payload,current_revision);
 RETURN current_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.change_store_business_link(subject uuid, target bigint, other bigint, action text, expected bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.change_store_business_link(subject uuid, target bigint, other bigint, action text, expected bigint, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.related_public_stores(target bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'id',s.id,'name',s.name,'city',s.city,'acceptingOrders',s.accepting_orders,
  'pickupEnabled',s.pickup_enabled,'deliveryEnabled',s.delivery_enabled AND (s.store_delivery_enabled OR s.platform_delivery_enabled),
  'serviceAreaIds',coalesce((SELECT jsonb_agg((area->>'serviceAreaId')::bigint ORDER BY (area->>'serviceAreaId')::bigint)
    FROM jsonb_array_elements(s.service_areas) area),'[]'::jsonb),
  'hasDeliveryAreas',jsonb_array_length(s.service_areas)>0,'scheduleEnabled',s.schedule_enabled,'openNow',s.open_now,
  'location',CASE WHEN p.latitude IS NULL THEN NULL ELSE jsonb_build_object('latitude',p.latitude,'longitude',p.longitude) END
 ) ORDER BY s.id),'[]'::jsonb)
 FROM merchants.discoverable_stores anchor
 JOIN merchants.store_business_members a ON a.store_id=anchor.id
 JOIN merchants.store_business_members b ON b.group_id=a.group_id
 JOIN merchants.discoverable_stores s ON s.id=b.store_id
 LEFT JOIN merchants.public_store_discovery_locations p ON p.id=s.id
 WHERE anchor.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.related_public_stores(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.related_public_stores(target bigint) TO scope_runtime;
