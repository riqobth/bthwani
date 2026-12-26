-- Run only against a local synthetic database. All changes roll back.
BEGIN;
DO $$
<<qualification>>
DECLARE
 target bigint; merchant uuid; reviewer uuid; unknown uuid:=gen_random_uuid();
 initial jsonb; result jsonb; revision bigint; digest text; image bytea;
BEGIN
 SELECT s.store_id,l.provider_subject INTO target,merchant
 FROM merchants.store_owners s JOIN merchants.merchants m ON m.id=s.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=s.store_id AND g.revoked_at IS NULL
 JOIN merchants.direct_stores d ON d.id=s.store_id ORDER BY s.store_id LIMIT 1;
 SELECT l.provider_subject INTO reviewer FROM identity.identity_links l JOIN operators.operators o
  ON o.person_id=l.person_id AND o.state='active' ORDER BY o.person_id LIMIT 1;
 IF target IS NULL OR merchant IS NULL OR reviewer IS NULL THEN RAISE EXCEPTION 'Synthetic owner and reviewer required'; END IF;
 IF has_table_privilege('scope_runtime','merchants.store_media_assets','SELECT') OR
  has_table_privilege('scope_runtime','merchants.store_media_attestations','SELECT') OR
  NOT has_function_privilege('scope_runtime','merchants.read_store_media(uuid,bigint,boolean)','EXECUTE')
 THEN RAISE EXCEPTION 'Store media privileges are incorrect'; END IF;
 initial:=merchants.read_store_media(merchant,target,false);
 revision:=(initial->>'revision')::bigint;
 IF merchants.read_store_media(unknown,target,false)<>'404'::jsonb OR
  merchants.read_store_media(unknown,target,true)<>'404'::jsonb THEN RAISE EXCEPTION 'Unauthorized read'; END IF;
 IF merchants.read_store_media(merchant,target,NULL)<>'400'::jsonb OR
  merchants.change_store_media(merchant,target,NULL,revision,'publish',NULL,NULL,NULL)<>'400'::jsonb OR
  merchants.change_store_media(merchant,target,NULL,revision,'restore',NULL,NULL,1)<>'400'::jsonb OR
  merchants.change_store_media(reviewer,target,true,revision,'submit',NULL,NULL,NULL)<>'404'::jsonb OR
  merchants.change_store_media(reviewer,target,true,revision,'remove','{"kind":"logo"}',NULL,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Actor boundary accepted an invalid action'; END IF;
 -- A bounded PNG. The HTTP handler decodes and re-encodes uploaded images.
 image:=decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aXcAAAAASUVORK5CYII=','base64');
 digest:=encode(sha256(image),'hex');
 result:=merchants.change_store_media(merchant,target,false,revision,'upload',
  '{"kind":"logo","alt":"شعار الاختبار","rightsReference":"synthetic fixture","rightsConfirmed":true}',image,NULL);
 IF (result->>'revision')::bigint<>revision+1 OR result->'draft'->'logo'->>'digest'<>digest OR
  result->'draft'->'logo'->>'preview' IS NULL THEN RAISE EXCEPTION 'Draft upload failed: %',left(result::text,100); END IF;
 IF NOT EXISTS(SELECT FROM merchants.store_media_attestations a WHERE a.store_id=target AND
  a.revision=qualification.revision+1 AND a.digest=qualification.digest AND a.rights_reference='synthetic fixture') THEN
  RAISE EXCEPTION 'Merchant attestation was not retained'; END IF;
 IF merchants.change_store_media(merchant,target,false,revision,'submit',NULL,NULL,NULL)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Stale write accepted'; END IF;
 IF merchants.public_store_media_image(target,'logo',digest) IS NOT NULL THEN RAISE EXCEPTION 'Draft was public'; END IF;
 revision:=revision+1;
 result:=merchants.change_store_media(merchant,target,false,revision,'submit',NULL,NULL,NULL);
 IF result->>'state'<>'submitted' THEN RAISE EXCEPTION 'Submit failed'; END IF;
 revision:=revision+1;
 IF merchants.change_store_media(merchant,target,false,revision,'publish',NULL,NULL,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Merchant publication accepted'; END IF;
 result:=merchants.change_store_media(reviewer,target,true,revision,'publish',NULL,NULL,NULL);
 IF result->>'state'<>'published' OR merchants.public_store_media_image(target,'logo',digest) IS DISTINCT FROM image OR
  merchants.public_store_media_image(target,'cover',digest) IS NOT NULL THEN RAISE EXCEPTION 'Publication failed'; END IF;
 IF merchants.public_store_media(ARRAY[target])->0->'logo'->>'digest'<>digest OR
  merchants.public_store_media(ARRAY[target])->0->'logo' ? 'rightsReference' THEN RAISE EXCEPTION 'Public projection failed'; END IF;
 result:=merchants.store_media_revision(reviewer,target,revision+1);
 IF result->'draft'->'logo'->>'rightsReference' IS DISTINCT FROM 'synthetic fixture' OR
  merchants.store_media_revision(merchant,target,revision+1)<>'404'::jsonb THEN RAISE EXCEPTION 'Historical review boundary failed'; END IF;
 revision:=revision+1;
 result:=merchants.change_store_media(merchant,target,false,revision,'remove','{"kind":"logo"}',NULL,NULL);
 IF result->'draft'->'logo'<>'null'::jsonb OR merchants.public_store_media_image(target,'logo',digest) IS NULL
 THEN RAISE EXCEPTION 'Draft removal altered public image'; END IF;
 revision:=revision+1;
 result:=merchants.change_store_media(merchant,target,false,revision,'submit',NULL,NULL,NULL);
 revision:=revision+1;
 result:=merchants.change_store_media(reviewer,target,true,revision,'publish',NULL,NULL,NULL);
 IF merchants.public_store_media_image(target,'logo',digest) IS NOT NULL THEN RAISE EXCEPTION 'Removed image still public'; END IF;
 revision:=revision+1;
 result:=merchants.change_store_media(reviewer,target,true,revision,'restore',NULL,NULL,
  (initial->>'revision')::bigint+3);
 IF result->>'state'<>'published' OR merchants.public_store_media_image(target,'logo',digest) IS NULL
 THEN RAISE EXCEPTION 'Restore failed'; END IF;
 revision:=revision+1;
 image:=image||decode('00','hex');
 result:=merchants.change_store_media(merchant,target,false,revision,'upload',
  '{"kind":"logo","alt":"بديل مؤقت","rightsReference":"synthetic replacement","rightsConfirmed":true}',image,NULL);
 IF result->>'state'<>'draft' THEN RAISE EXCEPTION 'Replacement failed'; END IF;
 revision:=revision+1;
 result:=merchants.change_store_media(merchant,target,false,revision,'remove','{"kind":"logo"}',NULL,NULL);
 IF EXISTS(SELECT FROM merchants.store_media_assets a WHERE a.store_id=target AND a.digest=encode(sha256(qualification.image),'hex')) OR
  merchants.public_store_media_image(target,'logo',digest) IS NULL THEN RAISE EXCEPTION 'Draft cleanup damaged history'; END IF;
END $$;
ROLLBACK;
