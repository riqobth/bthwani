import assert from "node:assert/strict";
import test from "node:test";
import { customerServicePopoverPosition } from "./customer-service-popover.ts";

test("places the service choices near the trigger without leaving the viewport", () => {
  assert.deepEqual(customerServicePopoverPosition({ x: 100, y: 40, width: 36, height: 36 }, 390, 800), { left: 12, top: 84 });
  assert.deepEqual(customerServicePopoverPosition({ x: 350, y: 40, width: 36, height: 36 }, 390, 800), { left: 158, top: 84 });
  assert.deepEqual(customerServicePopoverPosition({ x: 100, y: 740, width: 36, height: 36 }, 390, 800), { left: 12, top: 620 });
});
