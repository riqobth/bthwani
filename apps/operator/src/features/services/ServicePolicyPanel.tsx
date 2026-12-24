import { useCallback, useEffect, useRef, useState } from "react";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";
import {
  Alert,
  Button,
  Card,
  Form,
  Input,
  Modal,
  Space,
  Switch,
  Table,
  Tag,
  Typography,
} from "antd";
import {
  ServiceError,
  type productClient,
  type Session,
} from "@bthwani/api-client";
import { ServiceRecoveryList, findServicePolicy, useServiceWriteRecovery, type Readback } from "./ServiceWriteRecovery";
import { OperatorWriteScope } from '../session/OperatorWriteScope';
import {
  policyCheckpoint, reconcilePolicy, saveCheckpoint, type ServiceCheckpoint, type PolicyCheckpoint,
} from "./service-write-checkpoint";

type Client = ReturnType<typeof productClient>;
type Policy = Awaited<ReturnType<Client["operatorServicePolicies"]>>["items"][number];
type InputPolicy = Parameters<Client["saveOperatorServicePolicy"]>[1];
type Props = {
  client: Client;
  session: Session;
  active: boolean;
  refresh: number;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const codePattern = /^[a-z][a-z0-9_]{1,47}$/;
type Draft = {
  code: string;
  revision: number;
  name: string;
  active: boolean;
  requiresLocations: boolean;
  kinds: string;
  quoteTerms: string;
  cancellationTerms: string;
};
function emptyDraft(): Draft {
  return {
    code: "",
    revision: 0,
    name: "",
    active: false,
    requiresLocations: false,
    kinds: "",
    quoteTerms: "",
    cancellationTerms: "",
  };
}
function fromPolicy(p: Policy): Draft {
  return {
    code: p.code,
    revision: p.revision,
    name: p.name,
    active: p.active,
    requiresLocations: p.requiresLocations,
    kinds: p.requiredDocumentKinds.join(", "),
    quoteTerms: p.quoteTerms,
    cancellationTerms: p.cancellationTerms,
  };
}
function inputFor(d: Draft): InputPolicy | null {
  const kinds = d.kinds
    .split(/[,،]/)
    .map((x) => x.trim())
    .filter(Boolean);
  const text = (s: string, max: number) =>
    !!s.trim() && s === s.trim() && [...s].length <= max && !/\p{Cc}/u.test(s);
  if (
    !codePattern.test(d.code) ||
    !text(d.name, 120) ||
    !text(d.quoteTerms, 1000) ||
    !text(d.cancellationTerms, 1000) ||
    kinds.length > 8 ||
    new Set(kinds).size !== kinds.length ||
    kinds.some((k) => !codePattern.test(k))
  )
    return null;
  return {
    code: d.code,
    revision: d.revision,
    name: d.name,
    active: d.active,
    requiresLocations: d.requiresLocations,
    requiredDocumentKinds: kinds,
    quoteTerms: d.quoteTerms,
    cancellationTerms: d.cancellationTerms,
  };
}

export function ServicePolicyPanel({
  ...props
}: Props) {
  return <OperatorWriteScope {...props}>{scope => <PolicyWorkspace key={scope} {...props} scope={scope}/>}</OperatorWriteScope>;
}

function PolicyWorkspace({
  client,
  session,
  active,
  refresh,
  onUnauthorized,
  onForbidden,
  scope,
}: Props & {scope: string}) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  type Page = Awaited<ReturnType<Client["operatorServicePolicies"]>>;
  const [rowsRead, setRowsRead] = useState<{
      session: Session;
      page: Page;
    } | null>(null),
    [readError, setReadError] = useState("");
  const [after, setAfter] = useState<string>();
  const [history, setHistory] = useState<(string | undefined)[]>([]);
  const page = active && rowsRead?.session === session ? rowsRead.page : null;
  const rows = page?.items ?? null;
  const [draftSession, setDraftSession] = useState<Session>();
  const [attempt, setAttempt] = useState(0),
    [draft, setDraft] = useState<Draft | null>(null);
  const [review, setReview] = useState<InputPolicy | null>(null),
    [pending, setPending] = useState<InputPolicy | null>(null);
  const [recovering, setRecovering] = useState<PolicyCheckpoint | null>(null);
  const [busy, setBusy] = useState(false),
    [notice, setNotice] = useState("");
  const currentSession = useRef(session);
  currentSession.current = session;
  const inspect = useCallback(async (c: ServiceCheckpoint): Promise<Readback> => {
    if (c.kind !== "policy") throw new Error("Invalid checkpoint");
    const p = await findServicePolicy(client, session, c.code);
    return {
      result: await reconcilePolicy(c, p),
      summary: p ? `الإصدار الحالي ${p.revision} · ${p.name}\n${p.active ? "مفعّلة" : "غير مفعّلة"} · ${p.requiresLocations ? "الموقعان مطلوبان" : "الموقعان اختياريان"}\nشروط العرض: ${p.quoteTerms}\nشروط الإلغاء: ${p.cancellationTerms}\nالوثائق: ${p.requiredDocumentKinds.join("، ") || "لا توجد"}` : "لا توجد سياسة منشورة لهذا الرمز.",
    };
  }, [client, session]);
  const recovery = useServiceWriteRecovery(scope, "policy", active, inspect, onUnauthorized, onForbidden);
  // biome-ignore lint/correctness/useExhaustiveDependencies: Refresh and retry deliberately reload the current policies.
  useEffect(() => {
    let live = true;
    setRowsRead(null);
    setReadError("");
    if (!active) return;
    void client
      .operatorServicePolicies(session, after)
      .then((data) => {
        if (live) setRowsRead({ session, page: data });
      })
      .catch((e: unknown) => {
        if (!live) return;
        if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
          setRowsRead(null);
          handleScopedError(e);
          if (e.status === 403) setReadError("لا تتوفر صلاحية عرض سياسات الخدمات لهذا الحساب.");
        } else {
          setReadError("تعذّر تحميل سياسات الخدمات.");
        }
      });
    return () => {
      live = false;
    };
  }, [client, session, active, after, refresh, attempt, handleScopedError]);
  // biome-ignore lint/correctness/useExhaustiveDependencies: Clear private drafts whenever the session changes.
  useEffect(() => {
    setDraft(null);
    setReview(null);
    setPending(null);
    setRecovering(null);
    setNotice("");
    setBusy(false);
  }, [session]);
  function edit(p?: Policy) {
    if (!recovery.ready || recovery.items.length) return;
    setDraftSession(session);
    setNotice("");
    setDraft(p ? fromPolicy(p) : emptyDraft());
    setReview(null);
    setRecovering(null);
  }
  async function resume(c: ServiceCheckpoint) {
    if (c.kind !== "policy") return;
    try {
      const p = await findServicePolicy(client, session, c.code);
      if (currentSession.current !== session) return;
      if ((p?.revision ?? 0) !== c.revision) { await recovery.check(); return; }
      setDraftSession(session);
      setRecovering(c);
      setDraft(p ? fromPolicy(p) : {...emptyDraft(), code: c.code});
      setReview(null);
      setNotice("");
    } catch {
      await recovery.check();
    }
  }
  function update<K extends keyof Draft>(key: K, value: Draft[K]) {
    setDraft((d) => (d ? { ...d, [key]: value } : d));
  }
  async function prepare() {
    if (!draft) return;
    const input = inputFor(draft);
    if (!input) {
      setNotice("راجع رمز الخدمة والاسم والوثائق وشروط العرض والإلغاء.");
      return;
    }
    try {
      if (recovering && (await policyCheckpoint(input)).digest !== recovering.digest) {
        setNotice("القيم لا تطابق الطلب السابق. أعد إدخال القيم الأصلية تمامًا.");
        return;
      }
    } catch { setNotice("تعذّر التحقق الآمن من الطلب."); return; }
    setNotice("");
    setReview(input);
  }
  async function save(input: InputPolicy) {
    if (busy) return;
    setPending(input);
    setBusy(true);
    setNotice("");
    let checkpoint: PolicyCheckpoint | undefined;
    try {
      checkpoint = await policyCheckpoint(input);
      if (recovering && checkpoint.digest !== recovering.digest) throw new Error("Changed recovery intent");
      saveCheckpoint(scope, checkpoint);
      const saved = await client.saveOperatorServicePolicy(session, input);
      await recovery.complete(checkpoint);
      if (currentSession.current !== session) return;
      setDraft(null);
      setReview(null);
      setPending(null);
      setRecovering(null);
      setAttempt((n) => n + 1);
      setNotice(`حُفظ إصدار السياسة رقم ${saved.revision}.`);
    } catch (e) {
      if (currentSession.current !== session) return;
      if (
        e instanceof ServiceError &&
        [400, 401, 403, 409].includes(e.status)
      ) {
        // A conflict can follow a lost earlier response. Read back the current policy.
        if (e.status === 400 && checkpoint) await recovery.complete(checkpoint);
        await recovery.check();
        setPending(null);
        setReview(null);
        setDraft(null);
        setRecovering(null);
        setAttempt((n) => n + 1);
        if (e.status === 401 || e.status === 403) {
          setRowsRead(null);
          handleScopedError(e);
          if (e.status === 403) setReadError("لا تتوفر صلاحية تعديل سياسات الخدمات لهذا الحساب.");
        } else {
          setNotice("لم تُحفظ السياسة. حدّث القائمة وراجع الإصدار الحالي.");
        }
      } else {
        setPending(null);
        setReview(null);
        setDraft(null);
        setRecovering(null);
        await recovery.check();
        setNotice("لم تتأكد نتيجة الحفظ. راجع الطلب المحفوظ لاستعادته.");
      }
    } finally {
      if (currentSession.current === session) setBusy(false);
    }
  }
  return (
    <Card
      title="سياسات طلبات الخدمات"
      extra={
        <Button onClick={() => setAttempt((n) => n + 1)} disabled={busy}>
          تحديث
        </Button>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <ServiceRecoveryList {...recovery} onRetry={c => void resume(c)}/>
        <Typography.Text type="secondary">
          تحدد السياسة الخدمات المتاحة والوثائق والمواضع وشروط العرض والإلغاء.
          لا تُفعّل أي خدمة افتراضيًا.
        </Typography.Text>
        {notice && !draft ? (
          <Alert type="info" title={notice} showIcon />
        ) : null}
        {readError ? (
          <Alert
            type="warning"
            title={readError}
            action={
              <Button onClick={() => setAttempt((n) => n + 1)}>
                إعادة المحاولة
              </Button>
            }
          />
        ) : null}
        <Table<Policy>
          rowKey="code"
          dataSource={rows ?? []}
          loading={!rows && !readError}
          pagination={false}
          scroll={{ x: "max-content" }}
          columns={[
            {
              title: "الخدمة",
              dataIndex: "name",
              render: (name, p) => (
                <span>
                  {name} · {p.code}
                </span>
              ),
            },
            { title: "الإصدار", dataIndex: "revision" },
            {
              title: "الحالة",
              render: (_, p) => (
                <Tag color={p.active ? "success" : "default"}>
                  {p.active ? "مفعّلة" : "غير مفعّلة"}
                </Tag>
              ),
            },
            {
              title: "الإجراء",
              render: (_, p) => (
                <Button size="small" onClick={() => edit(p)} disabled={!!draft || !recovery.ready || recovery.items.length > 0}>
                  مراجعة السياسة
                </Button>
              ),
            },
          ]}
        />
        <Space>
          <Button disabled={!history.length || !!draft} onClick={() => {
            setAfter(history.at(-1));
            setHistory(h => h.slice(0, -1));
          }}>الصفحة السابقة</Button>
          <Button disabled={!page?.more || !!draft} onClick={() => {
            const last = page?.items.at(-1);
            if (last) { setHistory(h => [...h, after]); setAfter(last.code); }
          }}>السياسات التالية</Button>
        </Space>
        <Button
          type="primary"
          disabled={!rows || !!draft || !recovery.ready || recovery.items.length > 0}
          onClick={() => edit()}
        >
          إنشاء سياسة خدمة
        </Button>
      </Space>
      <Modal
        title={draft?.revision ? "تعديل سياسة الخدمة" : "إنشاء سياسة خدمة"}
        open={active && draftSession === session && !!draft && !review}
        onCancel={() => {
          setDraft(null);
          setRecovering(null);
          setNotice("");
        }}
        footer={
          <Space>
            <Button onClick={() => { setDraft(null); setRecovering(null); }}>إلغاء</Button>
            <Button type="primary" onClick={prepare}>
              مراجعة السياسة
            </Button>
          </Space>
        }
      >
        {draft ? (
          <Form layout="vertical">
            {notice ? <Alert type="warning" title={notice} showIcon /> : null}
            <Form.Item label="رمز الخدمة" htmlFor="service-policy-code">
              <Input
                id="service-policy-code"
                value={draft.code}
                disabled={draft.revision > 0}
                maxLength={48}
                onChange={(e) => update("code", e.target.value)}
              />
            </Form.Item>
            <Form.Item label="اسم الخدمة" htmlFor="service-policy-name">
              <Input
                id="service-policy-name"
                value={draft.name}
                maxLength={120}
                onChange={(e) => update("name", e.target.value)}
              />
            </Form.Item>
            <Form.Item label="تفعيل الخدمة" htmlFor="service-policy-active">
              <Switch
                id="service-policy-active"
                checked={draft.active}
                onChange={(v) => update("active", v)}
              />
            </Form.Item>
            <Form.Item
              label="اشتراط موقعي البداية والنهاية"
              htmlFor="service-policy-locations"
            >
              <Switch
                id="service-policy-locations"
                checked={draft.requiresLocations}
                onChange={(v) => update("requiresLocations", v)}
              />
            </Form.Item>
            <Form.Item
              label="رموز الوثائق المطلوبة، مفصولة بفاصلة"
              htmlFor="service-policy-kinds"
            >
              <Input
                id="service-policy-kinds"
                value={draft.kinds}
                onChange={(e) => update("kinds", e.target.value)}
              />
            </Form.Item>
            <Form.Item label="شروط العرض" htmlFor="service-policy-quote-terms">
              <Input
                id="service-policy-quote-terms"
                value={draft.quoteTerms}
                maxLength={1000}
                onChange={(e) => update("quoteTerms", e.target.value)}
              />
            </Form.Item>
            <Form.Item
              label="شروط الإلغاء"
              htmlFor="service-policy-cancel-terms"
            >
              <Input
                id="service-policy-cancel-terms"
                value={draft.cancellationTerms}
                maxLength={1000}
                onChange={(e) => update("cancellationTerms", e.target.value)}
              />
            </Form.Item>
          </Form>
        ) : null}
      </Modal>
      <Modal
        title="تأكيد إصدار سياسة الخدمة"
        open={active && draftSession === session && !!review}
        onCancel={() => {
          if (!pending) {
            setReview(null);
            setNotice("");
          }
        }}
        closable={!pending}
        mask={{ closable: !pending }}
        footer={
          review ? (
            <Space>
              {!pending ? (
                <Button
                  onClick={() => {
                    setReview(null);
                    setNotice("");
                  }}
                >
                  رجوع للتعديل
                </Button>
              ) : null}
              <Button
                type="primary"
                loading={busy}
                onClick={() => void save(pending ?? review)}
              >
                {pending ? "إعادة محاولة الحفظ نفسه" : "تأكيد حفظ السياسة"}
              </Button>
            </Space>
          ) : null
        }
      >
        {review ? (
          <Space orientation="vertical" style={{ width: "100%" }}>
            <Typography.Text strong>
              {review.name} · {review.code}
            </Typography.Text>
            <Typography.Text>
              {review.active ? "سيتم تفعيل الخدمة" : "ستبقى الخدمة غير مفعّلة"}
            </Typography.Text>
            <Typography.Text>
              {review.requiresLocations
                ? "الموقعان مطلوبان"
                : "الموقعان اختياريان"}
            </Typography.Text>
            <Typography.Text>
              الوثائق: {review.requiredDocumentKinds.join("، ") || "لا توجد"}
            </Typography.Text>
            <Typography.Text>شروط العرض: {review.quoteTerms}</Typography.Text>
            <Typography.Text>
              شروط الإلغاء: {review.cancellationTerms}
            </Typography.Text>
            {notice ? <Alert type="warning" title={notice} /> : null}
          </Space>
        ) : null}
      </Modal>
    </Card>
  );
}
