-- +goose Up
CREATE VIEW geography.public_cities AS
SELECT id, country_code, name
FROM geography.cities
WHERE active;

REVOKE ALL ON TABLE geography.public_cities FROM PUBLIC;
GRANT SELECT ON TABLE geography.public_cities TO scope_runtime;
