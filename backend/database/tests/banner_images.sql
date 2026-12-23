\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE b jsonb; id bigint; rev bigint; d text; failed boolean:=false;
 actor uuid:='00000000-0000-0000-0000-000000000001';
 img bytea:=decode('ffd8ff0102030405060708091011121314','hex');
BEGIN
 b:=content.operator_create_banner('صورة اختبارية','','','browse','accent','draft',0);
 id:=(b->>'id')::bigint;
 b:=content.set_operator_banner_image(id,1,img,'وصف','مرجع اختباري',actor);
 rev:=(b->>'revision')::bigint;
 d:=b->'image'->>'digest';
 ASSERT rev=2 AND length(d)=64 AND b->'image'->>'alt'='وصف';
 ASSERT NOT (b::text LIKE '%مرجع اختباري%');
 ASSERT content.public_banner_image(id,d) IS NULL;
 ASSERT content.operator_banner_image(id)->>'rightsReference'='مرجع اختباري';
 BEGIN
  PERFORM content.set_operator_banner_image(id,1,img,'وصف','مرجع',actor);
 EXCEPTION WHEN serialization_failure THEN failed:=true;
 END;
 ASSERT failed;
 b:=content.operator_update_banner(id,rev,'صورة اختبارية','','','browse','accent','published',0);
 rev:=(b->>'revision')::bigint;
 ASSERT content.public_banner_image(id,d)=img;
 failed:=false;
 BEGIN
  PERFORM content.set_operator_banner_image(id,rev,img,'وصف','مرجع',actor);
 EXCEPTION WHEN serialization_failure THEN failed:=true;
 END;
 ASSERT failed;
 b:=content.operator_update_banner(id,rev,'صورة اختبارية','','','browse','accent','draft',0);
 b:=content.set_operator_banner_image(id,(b->>'revision')::bigint,''::bytea,'','',actor);
 ASSERT b->'image'='null'::jsonb AND content.public_banner_image(id,d) IS NULL;
 ASSERT NOT has_table_privilege(current_user,'content.banner_image_history','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
