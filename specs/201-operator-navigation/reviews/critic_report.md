# Critic review

- The new overview initially lacked a panel registration. Registered it in OperatorPanels.
- Unstable session callbacks caused repeated reads in visited tabs. Stabilized the callbacks.
- Expired search sessions retained old results. A 401 now clears the session.
- Full campaign reads remain unbounded. Documented the limit and scaling trigger in the specification.
- Search 403 remains scoped to the search source.
