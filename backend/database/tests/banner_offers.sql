\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE b jsonb; page jsonb; second_page jsonb; first_id bigint; cursor_id bigint; digest text;
 i integer; actor uuid:='00000000-0000-0000-0000-000000000001';
 img bytea:=decode('ffd8ff0102030405060708091011121314','hex');
BEGIN
 FOR i IN 1..26 LOOP
  b:=content.operator_create_banner('لافتة مصورة '||i,'','','browse','accent','draft',i);
  b:=content.set_operator_banner_image((b->>'id')::bigint,1,img,'وصف','مرجع',actor);
  b:=content.operator_update_banner((b->>'id')::bigint,2,'لافتة مصورة '||i,'','','browse','accent','published',i);
  IF i=1 THEN first_id:=(b->>'id')::bigint;digest:=b->'image'->>'digest'; END IF;
 END LOOP;
 page:=content.public_banner_page(0);
 ASSERT jsonb_array_length(page)=25;
 cursor_id:=(page->23->>'id')::bigint;
 second_page:=content.public_banner_page(cursor_id);
 ASSERT jsonb_array_length(second_page)=2 AND (second_page->1->>'id')::bigint=first_id;
 ASSERT content.public_banner_image(first_id,digest)=img;
 SELECT value INTO b FROM jsonb_array_elements(second_page) WHERE (value->>'id')::bigint=first_id;
 b:=content.operator_update_banner(first_id,(b->>'revision')::bigint,'مؤرشفة','','','browse','accent','archived',1);
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(content.public_banner_page(cursor_id)) v WHERE (v->>'id')::bigint=first_id);
 ASSERT content.public_banner_image(first_id,digest) IS NULL;
END;
$$;
ROLLBACK;
