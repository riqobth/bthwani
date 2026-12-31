import assert from "node:assert/strict";
import test from "node:test";
import { localTimeToUtc } from "./reservation-local-time.ts";

test("converts wall time in the Store time zone without using the device zone", () => {
  assert.equal(
    localTimeToUtc("2027-01-15T12:30", "Asia/Aden"),
    "2027-01-15T09:30:00Z",
  );
  assert.equal(
    localTimeToUtc("2027-01-15T00:00", "Asia/Aden"),
    "2027-01-14T21:00:00Z",
  );
});

test("rejects invalid and nonexistent local times", () => {
  assert.equal(localTimeToUtc("2027-02-30T12:00", "Asia/Aden"), null);
  assert.equal(localTimeToUtc("2027-01-15T24:00", "Asia/Aden"), null);
  assert.equal(localTimeToUtc("2027-01-15T12:00", "Not/AZone"), null);
});

test("rejects daylight-saving wall times that do not exist", () => {
  assert.equal(localTimeToUtc("2027-03-14T02:30", "America/New_York"), null);
});
