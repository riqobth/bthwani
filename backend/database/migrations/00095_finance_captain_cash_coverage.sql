-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.confirm_captain_pay_custody() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF finance.platform_cash_selected(NEW.order_id) THEN
    PERFORM finance.confirm_captain_earnings(NEW.order_id);
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.confirm_captain_pay_custody() FROM PUBLIC;
