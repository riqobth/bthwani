import { useEffect, useState, type ReactNode } from 'react';
import { Alert, Button } from 'antd';
import { ServiceError, type productClient, type Session } from '@bthwani/api-client';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
  children: (scope: string) => ReactNode;
};

// Bind recovery records to the verified account before exposing or sending them.
export function OperatorWriteScope({client, session, active, onUnauthorized, onForbidden, children}: Props) {
  const [verified, setVerified] = useState<{client: typeof client; session: Session; scope: string; attempt: number}>();
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    setFailed(false);
    if (!active) { setVerified(undefined); return; }
    void client.me(session).then(() => {
      const scope = client.context(session);
      if (!scope || !/^[a-f0-9]{64}$/.test(scope)) throw new Error('Missing account scope');
      if (live) setVerified({client, session, scope, attempt});
    }).catch((e: unknown) => {
      if (!live) return;
      if (e instanceof ServiceError && e.status === 401) onUnauthorized();
      else if (e instanceof ServiceError && e.status === 403) onForbidden();
      else setFailed(true);
    });
    return () => { live = false; };
  }, [client, session, active, onUnauthorized, onForbidden, attempt]);
  if (!active) return null;
  if (!verified || verified.client !== client || verified.session !== session || verified.attempt !== attempt)
    return failed ? <Alert type="warning" title="تعذّر التحقق من الحساب"
      action={<Button onClick={() => setAttempt(n => n + 1)}>إعادة المحاولة</Button>}/>
      : <Alert type="info" title="جارٍ التحقق من الحساب…"/>;
  return <AccountScope key={verified.scope}>{children(verified.scope)}</AccountScope>;
}

function AccountScope({children}: {children: ReactNode}) { return children; }
