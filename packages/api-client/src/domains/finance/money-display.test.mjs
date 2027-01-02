import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "money-display.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: {
    module: ts.ModuleKind.ESNext,
    target: ts.ScriptTarget.ES2022,
  },
});
const { formatMoney, parseMoneyInput, moneyInputText } = await import(
  `data:text/javascript;base64,${Buffer.from(outputText).toString("base64")}`
);

test("formatMoney isolates YER-SANAA and YER-ADEN with distinct labels", () => {
  assert.equal(formatMoney(150050, "YER-SANAA"), "1,500.50 ر.ي (قديم)");
  assert.equal(formatMoney(150050, "YER-ADEN"), "1,500.50 ر.ي (جديد)");
  assert.equal(formatMoney(150050, "YER"), "1,500.50 YER");
  assert.equal(formatMoney(-25000, "YER-ADEN"), "-250.00 ر.ي (جديد)");
  assert.equal(formatMoney(1234n, "YER-SANAA"), "12.34 ر.ي (قديم)");
});

test("parseMoneyInput and moneyInputText support regional Yemen currencies", () => {
  assert.equal(parseMoneyInput("125.50", "YER-SANAA"), 12550);
  assert.equal(parseMoneyInput("١٢٥٫٥٠", "YER-ADEN"), 12550);
  assert.equal(parseMoneyInput("10.00", "YER-FOO"), null);
  assert.equal(moneyInputText(12550, "YER-SANAA"), "125.50");
  assert.equal(moneyInputText(12550, "YER-ADEN"), "125.50");
  assert.equal(moneyInputText(12550, "YER-FOO"), null);
});
