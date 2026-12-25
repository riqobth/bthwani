import { useCallback, useEffect, useMemo } from "react";
import { ServiceError, type Session, type productClient } from "@bthwani/api-client";
import { confirmOperatorAccount } from "./operator-scoped-access";

type Client = ReturnType<typeof productClient>;

// A resource grant can be revoked independently of the Operator account. Confirm
// account status before turning a scoped denial into a session-wide denial.
export function useOperatorScopedAccess(client: Client, session: Session, onUnauthorized: () => void, onForbidden: () => void) {
  const scope = useMemo(() => ({ active: true, epoch: 0, checking: false, client, session }), [client, session]);
  useEffect(() => {
    scope.active = true;
    return () => { scope.active = false; scope.epoch++; scope.checking = false; };
  }, [scope]);

  const capture = useCallback(() => {
    const epoch = scope.epoch;
    return () => scope.active && scope.epoch === epoch;
  }, [scope]);

  const handle = useCallback((err: unknown): boolean => {
    if (!(err instanceof ServiceError)) return false;
    if (err.status === 401) { if (scope.active) onUnauthorized(); return true; }
    if (err.status !== 403) return false;
    if (scope.active && !scope.checking) {
      const current = capture();
      scope.checking = true;
      void confirmOperatorAccount(
        () => scope.client.me(scope.session),
        error => error instanceof ServiceError && error.status === 401,
      ).then(outcome => {
        if (!current()) return;
        if (outcome === "forbidden") onForbidden();
        if (outcome === "unauthorized") onUnauthorized();
      }).finally(() => { if (current()) scope.checking = false; });
    }
    return true;
  }, [scope, capture, onUnauthorized, onForbidden]);
  return { capture, handle };
}
