-- +goose Up
-- A change request must refer to a different, already approved service.
ALTER TABLE fulfillment.captains ADD CONSTRAINT captain_service_request_change
 CHECK (requested_service IS NULL OR
        (service IS NOT NULL AND requested_service <> service));
