# Plan

Use ISO 4217 List One minor-unit exponents for display. The factual currency-code and exponent pairs come from the SIX maintenance agency list published 2026-09-17, SHA-256 `33139b438657d1cee116ba737807ea71d19d6de4b90f799a09c56f0cc6a1b0ff`. [Source](https://www.six-group.com/dam/download/financial-information/data-center/iso-currrency/lists/list-one.xml). Runtime locale defaults are unsuitable for monetary scaling because CLDR display digits can differ from ISO minor units, including YER. Review the mapping when currency data changes.

Format integer amounts without floating point division. Apply to purchase, catalogue, wallet and ledger views. Exercise zero-, two- and three-decimal currencies, large amounts and unknown codes.
