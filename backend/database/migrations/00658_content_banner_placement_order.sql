-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE ids bigint[]; position integer; destination integer; n integer; temporary bigint; step integer; target_sort integer; neighbor_sort integer; target_placement text;
BEGIN
 IF direction NOT IN ('up','down') OR direction IS NULL OR expected IS NULL OR neighbor_expected IS NULL
  OR expected<1 OR neighbor_expected<1 OR target IS NULL OR neighbor IS NULL OR target=neighbor THEN
  RAISE EXCEPTION 'invalid move' USING ERRCODE='22023';
 END IF;
 LOCK TABLE content.banners IN EXCLUSIVE MODE;
 SELECT placement INTO target_placement FROM content.banners WHERE id=target;
 IF target_placement IS NULL THEN RETURN NULL; END IF;
 SELECT array_agg(id ORDER BY sort_order,id DESC) INTO ids FROM content.banners WHERE placement=target_placement;
 n:=coalesce(array_length(ids,1),0);
 position:=array_position(ids,target);
 IF position IS NULL THEN RETURN NULL; END IF;
 destination:=position+CASE direction WHEN 'up' THEN -1 ELSE 1 END;
 IF destination<1 OR destination>n OR ids[destination] IS DISTINCT FROM neighbor
  OR NOT EXISTS(SELECT FROM content.banners WHERE id=target AND revision=expected)
  OR NOT EXISTS(SELECT FROM content.banners WHERE id=neighbor AND revision=neighbor_expected) THEN
  RAISE EXCEPTION 'banner order changed' USING ERRCODE='40001';
 END IF;
 IF n>10001 THEN RAISE EXCEPTION 'too many banners to order' USING ERRCODE='22023'; END IF;
 SELECT sort_order INTO target_sort FROM content.banners WHERE id=target;
 SELECT sort_order INTO neighbor_sort FROM content.banners WHERE id=neighbor;
 IF target_sort<>neighbor_sort
  AND (SELECT count(*) FROM content.banners WHERE placement=target_placement AND sort_order=target_sort)=1
  AND (SELECT count(*) FROM content.banners WHERE placement=target_placement AND sort_order=neighbor_sort)=1 THEN
  UPDATE content.banners SET sort_order=CASE id WHEN target THEN neighbor_sort ELSE target_sort END,
   revision=revision+1,updated_at=clock_timestamp() WHERE id IN (target,neighbor);
 ELSE
  -- Equal values cannot be swapped. Normalize this placement to distinct
  -- bounded values while preserving every other banner's relative position.
  temporary:=ids[position]; ids[position]:=ids[destination]; ids[destination]:=temporary;
  step:=least(10,10000/greatest(n-1,1));
  UPDATE content.banners b SET sort_order=((ordered.ordinality-1)*step)::integer,
   revision=b.revision+1,updated_at=clock_timestamp()
  FROM unnest(ids) WITH ORDINALITY ordered(id,ordinality)
  WHERE b.id=ordered.id AND b.sort_order<>((ordered.ordinality-1)*step)::integer;
 END IF;
 RETURN content.operator_list_banners();
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) TO scope_runtime;
