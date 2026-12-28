-- +goose Up
-- New commitments require a selected Captain offer. Historical ride snapshots remain readable.
DROP FUNCTION mobility.operator_quote_ride(bigint,bigint,bigint,text);
DROP FUNCTION mobility.approve_customer_ride_fare(uuid,bigint,bigint);
