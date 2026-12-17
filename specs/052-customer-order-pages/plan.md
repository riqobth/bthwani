# Plan

Use the existing Customer/order identity index to select a bounded window
before joining expense-bearing projections. Reuse the Commerce order mapper,
existing Customer cards and auth scope. Keep a per-view stack of request
cutoffs for backward navigation. Use page-specific reading, retry and refresh.
