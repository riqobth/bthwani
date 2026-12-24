import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import { Alert, Button, Space, Typography } from "antd";
import { ServiceError, type productClient, type Session, type ServicePolicy } from "@bthwani/api-client";
import {
  checkpointPrefix, removeCheckpoint, savedCheckpoints, type CheckpointResult,
  type ServiceCheckpoint,
} from "./service-write-checkpoint";

type Client = ReturnType<typeof productClient>;
type ScopeProps = {
  client: Client;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

// The verified identity response binds browser storage to the current account.
export function ServiceWriteScope({children, ...props}: ScopeProps & {
  children: (scope: string) => ReactNode;
}) {
  const {client, session, active, onUnauthorized, onForbidden} = props;
  const [verified, setVerified] = useState<{client: Client; session: Session; scope: string; attempt: number}>();
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    setFailed(false);
    if (!active) return;
    void client.me(session).then(() => {
      const scope = client.context(session);
      if (!scope || !/^[a-f0-9]{64}$/.test(scope)) throw new Error("Missing account scope");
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
  return <ScopeContent key={verified.scope}>{children(verified.scope)}</ScopeContent>;
}
function ScopeContent({children}: {children: ReactNode}) { return children; }

// The page is bounded. Read until the requested code is found or the final page is reached.
export async function findServicePolicy(client: Client, session: Session, code: string): Promise<ServicePolicy | undefined> {
  let after: string | undefined;
  const cursors = new Set<string>();
  for (;;) {
    const page = await client.operatorServicePolicies(session, after);
    const found = page.items.find(p => p.code === code);
    if (found) return found;
    if (!page.more) return undefined;
    const next = page.items.at(-1)?.code;
    if (!next || cursors.has(next)) throw new Error("Invalid policy cursor");
    cursors.add(next);
    after = next;
  }
}

export type Readback = {result: CheckpointResult; summary: string};
type Recovery = {checkpoint: ServiceCheckpoint} & Readback;
export function useServiceWriteRecovery(
  scope: string, kind: ServiceCheckpoint["kind"], active: boolean,
  inspect: (c: ServiceCheckpoint) => Promise<Readback>,
  onUnauthorized: () => void, onForbidden: () => void,
) {
  const [items, setItems] = useState<Recovery[]>([]);
  const [ready, setReady] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const generation = useRef(0);
  const check = useCallback(async () => {
    const n = ++generation.current;
    setReady(false);
    setError("");
    if (!active) return;
    try {
      const saved = savedCheckpoints(scope, kind);
      const results = await Promise.all(saved.map(async checkpoint => ({
        checkpoint, ...await inspect(checkpoint),
      })));
      if (n !== generation.current) return;
      for (const item of results)
        if (item.result === "confirmed") removeCheckpoint(scope, item.checkpoint);
      if (results.some(r => r.result === "confirmed"))
        setMessage("تم التحقق من نتيجة الحفظ من السجل الحالي.");
      setItems(results.filter(r => r.result !== "confirmed"));
      setReady(true);
    } catch (e: unknown) {
      if (n !== generation.current) return;
      setItems([]);
      if (e instanceof ServiceError && e.status === 401) onUnauthorized();
      else if (e instanceof ServiceError && e.status === 403) onForbidden();
      else setError("تعذّر التحقق من الطلبات المحفوظة. أعد المحاولة قبل إصدار طلب جديد.");
    }
  }, [scope, kind, active, inspect, onUnauthorized, onForbidden]);
  useEffect(() => {
    void check();
    const prefix = checkpointPrefix(scope, kind);
    const storage = (e: StorageEvent) => {
      if (e.key === null || e.key.startsWith(prefix)) void check();
    };
    window.addEventListener("storage", storage);
    return () => { ++generation.current; window.removeEventListener("storage", storage); };
  }, [check, scope, kind]);
  async function acknowledge(c: ServiceCheckpoint) {
    setReady(false);
    try {
      // Re-read immediately before dismissing a superseded checkpoint.
      const result = (await inspect(c)).result;
      if (result !== "superseded" && result !== "verify") { await check(); return; }
      removeCheckpoint(scope, c);
      setMessage("تمت مراجعة الإصدار الحالي. احتفظنا بالإصدار الموجود في السجل.");
      await check();
    } catch {
      setError("تعذّر التحقق من الإصدار الحالي.");
      setReady(false);
    }
  }
  async function complete(c: ServiceCheckpoint) {
    try {
      removeCheckpoint(scope, c);
      await check();
    } catch {
      setReady(false);
      setError("تعذّر تنظيف الطلب المحفوظ.");
    }
  }
  return {items, ready, error, message, check, acknowledge, complete};
}

export function ServiceRecoveryList({items, ready, error, message, check, acknowledge, onRetry}: {
  items: Recovery[];
  ready: boolean;
  error: string;
  message: string;
  check: () => Promise<void>;
  acknowledge: (c: ServiceCheckpoint) => Promise<void>;
  onRetry: (c: ServiceCheckpoint) => void;
}) {
  return <Space orientation="vertical" style={{width: "100%"}}>
    {error ? <Alert type="warning" showIcon title={error}
      action={<Button onClick={() => void check()}>إعادة التحقق</Button>}/> : null}
    {message ? <Alert type="info" showIcon title={message}/> : null}
    {ready && items.map(({checkpoint: c, result, summary}) =>
      <Alert key={c.kind === "quote" ? c.requestId : c.digest} type="warning" showIcon
        title={c.kind === "quote" ? `نتيجة عرض الطلب #${c.id} غير محسومة` : `نتيجة سياسة ${c.code} غير محسومة`}
        description={<Space orientation="vertical">
          <Typography.Text>{result === "retry"
            ? "أعد إدخال القيم نفسها للتحقق وإعادة إرسال الطلب نفسه."
            : result === "verify"
              ? "يتطابق المحتوى الحالي مع الطلب المحفوظ. لا تُظهر القراءة هوية مصدر العرض، لذا راجعه قبل المتابعة."
              : "تغيّر الإصدار الحالي. راجعه قبل المتابعة، فقد يكون الطلب السابق قد حُفظ ثم استُبدل."}</Typography.Text>
          <Typography.Text style={{whiteSpace: "pre-wrap"}}>{summary}</Typography.Text>
        </Space>}
        action={result === "retry"
          ? <Button onClick={() => onRetry(c)}>استعادة الطلب</Button>
          : <Button onClick={() => void acknowledge(c)}>تأكيد مراجعة الإصدار الحالي</Button>}/>)}
  </Space>;
}
