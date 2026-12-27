-- +goose Up
CREATE SCHEMA appearance;
GRANT USAGE ON SCHEMA appearance TO scope_runtime;

CREATE SCHEMA catalog;
GRANT USAGE ON SCHEMA catalog TO scope_runtime;

CREATE SCHEMA commerce;
GRANT USAGE ON SCHEMA commerce TO scope_runtime;

CREATE SCHEMA content;
GRANT USAGE ON SCHEMA content TO scope_runtime;

CREATE SCHEMA developer;
GRANT USAGE ON SCHEMA developer TO scope_runtime;

CREATE SCHEMA discovery;
GRANT USAGE ON SCHEMA discovery TO scope_runtime;

CREATE SCHEMA finance;
GRANT USAGE ON SCHEMA finance TO scope_runtime;

CREATE SCHEMA fulfillment;
GRANT USAGE ON SCHEMA fulfillment TO scope_runtime;

CREATE SCHEMA geography;
GRANT USAGE ON SCHEMA geography TO scope_runtime;

CREATE SCHEMA identity;
GRANT USAGE ON SCHEMA identity TO scope_runtime;

CREATE SCHEMA inventory;
GRANT USAGE ON SCHEMA inventory TO scope_runtime;

CREATE SCHEMA logistics;
GRANT USAGE ON SCHEMA logistics TO scope_runtime;

CREATE SCHEMA merchants;
GRANT USAGE ON SCHEMA merchants TO scope_runtime;

CREATE SCHEMA mobility;
GRANT USAGE ON SCHEMA mobility TO scope_runtime;

CREATE SCHEMA notifications;
GRANT USAGE ON SCHEMA notifications TO scope_runtime;

CREATE SCHEMA operators;
GRANT USAGE ON SCHEMA operators TO scope_runtime;

CREATE SCHEMA promotions;
GRANT USAGE ON SCHEMA promotions TO scope_runtime;

CREATE SCHEMA shopping;
GRANT USAGE ON SCHEMA shopping TO scope_runtime;

CREATE SCHEMA support;
GRANT USAGE ON SCHEMA support TO scope_runtime;

CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;
