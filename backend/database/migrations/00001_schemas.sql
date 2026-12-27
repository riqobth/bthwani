-- +goose Up
CREATE SCHEMA appearance;

CREATE SCHEMA catalog;

CREATE SCHEMA commerce;

CREATE SCHEMA content;

CREATE SCHEMA developer;

CREATE SCHEMA discovery;

CREATE SCHEMA finance;

CREATE SCHEMA fulfillment;

CREATE SCHEMA geography;

CREATE SCHEMA identity;

CREATE SCHEMA inventory;

CREATE SCHEMA logistics;

CREATE SCHEMA merchants;

CREATE SCHEMA mobility;

CREATE SCHEMA notifications;

CREATE SCHEMA operators;

CREATE SCHEMA promotions;

CREATE SCHEMA shopping;

CREATE SCHEMA support;

CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;
