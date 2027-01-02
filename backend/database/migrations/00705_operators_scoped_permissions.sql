-- +goose Up
-- Scoped permissions for Company finance and workforce operations (#109, #110, #111).
-- Keeps Operator authorization explicit per responsibility (read vs write) instead of
-- treating every active operator as implicitly authorized for sensitive company data.
CREATE TABLE operators.permissions (
    operator_id bigint NOT NULL REFERENCES operators.operators(id) ON DELETE CASCADE,
    permission_key text NOT NULL CHECK (permission_key IN (
        'company_finance:read',
        'company_finance:write',
        'company_workforce:read',
        'company_workforce:write'
    )),
    granted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    granted_by uuid,
    revoked_at timestamptz,
    PRIMARY KEY (operator_id, permission_key)
);

REVOKE ALL ON TABLE operators.permissions FROM PUBLIC, scope_runtime;

-- Check whether an active operator currently holds an active permission grant.
-- +goose StatementBegin
CREATE FUNCTION operators.has_permission(subject uuid, perm_key text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT EXISTS (
        SELECT 1
        FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id = l.person_id AND op.state = 'active'
        JOIN operators.permissions p ON p.operator_id = op.id
        WHERE l.provider_subject = subject
          AND p.permission_key = perm_key
          AND p.revoked_at IS NULL
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION operators.has_permission(subject uuid, perm_key text) FROM PUBLIC;
GRANT ALL ON FUNCTION operators.has_permission(subject uuid, perm_key text) TO scope_runtime;

-- Grant a scoped permission to an operator (idempotent).
-- +goose StatementBegin
CREATE FUNCTION operators.grant_permission(actor uuid, target_operator bigint, perm_key text) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
    IF perm_key IS NULL OR perm_key NOT IN (
        'company_finance:read',
        'company_finance:write',
        'company_workforce:read',
        'company_workforce:write'
    ) THEN
        RETURN false;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM operators.operators WHERE id = target_operator AND state = 'active') THEN
        RETURN false;
    END IF;
    INSERT INTO operators.permissions(operator_id, permission_key, granted_by, granted_at, revoked_at)
    VALUES (target_operator, perm_key, actor, clock_timestamp(), NULL)
    ON CONFLICT (operator_id, permission_key)
    DO UPDATE SET granted_by = EXCLUDED.granted_by, granted_at = EXCLUDED.granted_at, revoked_at = NULL;
    RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION operators.grant_permission(actor uuid, target_operator bigint, perm_key text) FROM PUBLIC;

-- Revoke a scoped permission from an operator (idempotent).
-- +goose StatementBegin
CREATE FUNCTION operators.revoke_permission(target_operator bigint, perm_key text) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
    UPDATE operators.permissions
    SET revoked_at = clock_timestamp()
    WHERE operator_id = target_operator
      AND permission_key = perm_key
      AND revoked_at IS NULL;
    RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION operators.revoke_permission(target_operator bigint, perm_key text) FROM PUBLIC;
