import assert from "node:assert/strict";
import test from "node:test";
import {
  canRestoreCustomerServicePreference,
  customerServiceOptions,
  customerServiceRoute,
  isIncompleteCustomerServiceRoute,
  parseCustomerServiceKey,
} from "./customer-service-selection.ts";

test("only complete known service keys can be restored", () => {
  assert.equal(parseCustomerServiceKey("shopping"), "shopping");
  assert.equal(parseCustomerServiceKey("rides"), "rides");
  assert.equal(parseCustomerServiceKey("market"), "market");
  assert.equal(parseCustomerServiceKey("reservations"), "reservations");
  assert.equal(parseCustomerServiceKey("bookings"), null);
  assert.equal(parseCustomerServiceKey("open-market"), null);
  assert.equal(parseCustomerServiceKey("rides "), null);
  assert.equal(parseCustomerServiceKey(null), null);
});

test("direct routes for active services remain accessible", () => {
  assert.equal(isIncompleteCustomerServiceRoute({ market: "1" }), false);
  assert.equal(isIncompleteCustomerServiceRoute({ reservations: "1" }), false);
  assert.equal(isIncompleteCustomerServiceRoute({}, "/market"), false);
  assert.equal(isIncompleteCustomerServiceRoute({}, "/reservations"), false);
  assert.equal(
    isIncompleteCustomerServiceRoute({
      market: undefined,
      reservations: undefined,
    }),
    false,
  );
});

test("service selection targets existing Customer routes", () => {
  assert.equal(customerServiceRoute("shopping"), "/");
  assert.equal(customerServiceRoute("rides"), "/?rides=1");
  assert.equal(customerServiceRoute("market"), "/?market=1");
  assert.equal(customerServiceRoute("reservations"), "/?reservations=1");
});

test("the service selector exposes all active journeys", () => {
  assert.deepEqual(
    customerServiceOptions.map(({ key }) => key),
    ["shopping", "rides", "market", "reservations"],
  );
});

test("saved preferences restore only on a plain Customer launch", () => {
  assert.equal(canRestoreCustomerServicePreference("/", {}), true);
  assert.equal(canRestoreCustomerServicePreference("/rides", {}), false);
  assert.equal(canRestoreCustomerServicePreference("/store/12", {}), false);
  assert.equal(canRestoreCustomerServicePreference("/", { rides: "1" }), false);
  assert.equal(
    canRestoreCustomerServicePreference("/", { orders: "1" }),
    false,
  );
  assert.equal(
    canRestoreCustomerServicePreference("/", { supportRide: "99" }),
    false,
  );
  assert.equal(
    canRestoreCustomerServicePreference("/", { parcels: "1" }),
    false,
  );
  assert.equal(
    canRestoreCustomerServicePreference("/", { futureRoute: "1" }),
    false,
  );
  assert.equal(
    canRestoreCustomerServicePreference("/", { shopping: "1" }),
    false,
  );
  assert.equal(
    canRestoreCustomerServicePreference("/", { from: "notifications" }),
    false,
  );
  assert.equal(
    canRestoreCustomerServicePreference("/", { rides: undefined }),
    true,
  );
});
