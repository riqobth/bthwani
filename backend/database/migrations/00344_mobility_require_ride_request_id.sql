-- +goose Up
-- A ride submission must be recoverable by its original request ID.
ALTER TABLE mobility.rides ALTER COLUMN request_id SET NOT NULL;

-- The old overloads could create rides without a recoverable request ID.
DROP FUNCTION mobility.request_ride(uuid, bigint, text, bigint, text, text);
DROP FUNCTION mobility.request_ride(uuid, bigint, text, bigint, text, text, uuid);
