import assert from "node:assert/strict";
import test from "node:test";
import {
  canRestoreCustomerServicePreference,
  customerServiceRoute,
  parseCustomerServiceKey,
} from "./customer-service-selection.ts";

test("only complete known service keys can be restored", () => {
  assert.equal(parseCustomerServiceKey("shopping"), "shopping");
  assert.equal(parseCustomerServiceKey("rides"), "rides");
  assert.equal(parseCustomerServiceKey("bookings"), null);
  assert.equal(parseCustomerServiceKey("open-market"), null);
  assert.equal(parseCustomerServiceKey("rides "), null);
  assert.equal(parseCustomerServiceKey(null), null);
});

test("service selection targets existing Customer routes", () => {
  assert.equal(customerServiceRoute("shopping"), "/");
  assert.equal(customerServiceRoute("rides"), "/?rides=1");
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
