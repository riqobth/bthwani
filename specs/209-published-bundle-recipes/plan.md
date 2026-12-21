# Plan

Keep publication state and command receipts separate from immutable recipes. Serialize commands under the owner and recipe locks. Public reads project the existing offer identity, current price and saleable central stock, grouping by physical stock for capacity. Keep list pages bounded.

Merchant manages publication with a durable retry slot scoped to account and Store. Customer adds component offers atomically to the existing cart, preserving any prior reviewed price. The standard checkout remains the only reservation and financial writer. Branch-only stock, bundle discounts and prepacked assembly remain outside this increment.
