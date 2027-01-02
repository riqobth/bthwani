import assert from "node:assert/strict";
import test from "node:test";
import { customerServicePopoverPosition } from "./customer-service-popover.ts";

test("positions the two-row service selector without leaving the viewport", () => {
  assert.deepEqual(customerServicePopoverPosition({ x: 100, y: 40, width: 36, height: 36 }, 390, 800),
    { left: 12, top: 84, width: 264, height: 180 });
  assert.deepEqual(customerServicePopoverPosition({ x: 350, y: 40, width: 36, height: 36 }, 390, 800),
    { left: 114, top: 84, width: 264, height: 180 });
  assert.deepEqual(customerServicePopoverPosition({ x: 100, y: 740, width: 36, height: 36 }, 390, 800),
    { left: 12, top: 552, width: 264, height: 180 });
  assert.deepEqual(customerServicePopoverPosition({ x: 100, y: 40, width: 36, height: 36 }, 300, 160),
    { left: 12, top: 12, width: 264, height: 136 });
});
