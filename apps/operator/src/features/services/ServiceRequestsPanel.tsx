import { RouteMapPreview } from '../geography/RouteMapPreview';
import { useCallback, useEffect, useRef, useState } from "react";
import {
  Alert,
  Button,
  Card,
  Descriptions,
  Form,
  Input,
  Modal,
  Space,
  Table,
  Tag,
  Typography,
} from "antd";
import {
  formatMoney,
  moneyInputText,
  parseMoneyInput,
  parcelQuoteTimeInput,
  parcelQuoteTimeInstant,
  parcelQuoteTimeLabel,
  ServiceError,
  type productClient,
  type Session,
} from "@bthwani/api-client";
import { ServiceRecoveryList, useServiceWriteRecovery, type Readback } from "./ServiceWriteRecovery";
import { OperatorWriteScope } from '../session/OperatorWriteScope';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';
import {
  quoteCheckpoint, reconcileQuote, saveCheckpoint, type QuoteCheckpoint, type ServiceCheckpoint,
} from "./service-write-checkpoint";
import { executionAction } from "./service-execution-checkpoint";
import { createServiceRequestNavigation } from "./service-request-navigation";
import { useServiceExecution } from "./use-service-execution";
import { ServiceCorrespondence } from "./ServiceCorrespondence";

type Client = ReturnType<typeof productClient>;
type Request = Awaited<ReturnType<Client["operatorServiceRequest"]>>;
type QuoteInput = Parameters<Client["quoteOperatorServiceRequest"]>[2];
type Props = {
  client: Client;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
const statusLabels = {
  requested: "بانتظار العرض",
  quoted: "عرض بانتظار العميل",
  accepted: "عرض مقبول",
  in_progress: "قيد التنفيذ",
  completed: "مكتمل",
  cancelled: "ملغي",
} as const;
type Draft = {
  session: Session;
  request: Request;
  amount: string;
  currency: string;
  scope: string;
  expiry: string;
};
type Pending = { id: number; input: QuoteInput };

export function ServiceRequestsPanel(props: Props) {
  return <OperatorWriteScope {...props}>{scope => <RequestsWorkspace key={scope} {...props} scope={scope}/>}</OperatorWriteScope>;
}

function RequestsWorkspace({
  client,
  session,
  active,
  onUnauthorized,
  onForbidden,
  scope,
}: Props & {scope: string}) {
  type Page = Awaited<ReturnType<Client["operatorServiceRequests"]>>;
  const [pageRead, setPageRead] = useState<{
    session: Session;
    before?: number;
    data: Page;
  } | null>(null);
  const [before, setBefore] = useState<number>();
  const [history, setHistory] = useState<(number | undefined)[]>([]);
  const [selected, setSelected] = useState<number>(),
    [detailRead, setDetailRead] = useState<{
      session: Session;
      data: Request;
    } | null>(null);
  const page =
    active && pageRead?.session === session && pageRead.before === before
      ? pageRead.data
      : null;
  const detail =
    active && detailRead?.session === session && detailRead.data.id === selected
      ? detailRead.data
      : null;
  const [refresh, setRefresh] = useState(0),
    [listError, setListError] = useState(""),
    [detailError, setDetailError] = useState("");
  const [draft, setDraft] = useState<Draft | null>(null),
    [review, setReview] = useState(false),
    [pending, setPending] = useState<Pending | null>(null);
  const [recovering, setRecovering] = useState<QuoteCheckpoint | null>(null);
  const [busy, setBusy] = useState(false),
    [submitted, setSubmitted] = useState(false),
    [notice, setNotice] = useState(""),
    [downloading, setDownloading] = useState<number>();
  const [navigation] = useState(createServiceRequestNavigation);
  const context = useRef({ session, active, selected, quoteOpen: !!draft || !!pending });
  context.current = { session, active, selected, quoteOpen: !!draft || !!pending };
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const execution = useServiceExecution({
    client, session, scope, handleScopedError, captureNavigation: navigation.capture,
    onCommitted: (request, visit) => {
      if (!context.current.active || context.current.session !== session) return;
      setRefresh(n => n + 1);
      // A later selection, page change or open quote owns the workspace.
      if (context.current.quoteOpen) return;
      navigation.applyIfCurrent(visit, () => {
        setSelected(request.id);
        setDetailRead({session, data: request});
        setNotice("سُجّل أمر تنفيذ الخدمة وتأكدت نتيجته.");
      });
    },
  });
  const same = (s: Session, id: number) =>
    context.current.session === s &&
    context.current.active &&
    context.current.selected === id;
  const inspect = useCallback(async (c: ServiceCheckpoint): Promise<Readback> => {
    if (c.kind !== "quote") throw new Error("Invalid checkpoint");
    const r = await client.operatorServiceRequest(session, c.id);
    return {
      result: await reconcileQuote(c, r),
      summary: r.quote
        ? `الإصدار الحالي ${r.revision} · ${formatMoney(r.quote.amountMinor, r.quote.currency)}\n${r.quote.scope}\n${parcelQuoteTimeLabel(r.quote.expiresAt)}`
        : `الإصدار الحالي ${r.revision} · ${statusLabels[r.status]}`,
    };
  }, [client, session]);
  const recovery = useServiceWriteRecovery(scope, "quote", active, inspect, handleScopedError);
  // biome-ignore lint/correctness/useExhaustiveDependencies: Clear private state whenever the session changes.
  useEffect(() => {
    navigation.advance();
    setBefore(undefined);
    setHistory([]);
    setSelected(undefined);
    setDraft(null);
    setReview(false);
    setPending(null);
    setRecovering(null);
    setSubmitted(false);
    setBusy(false);
    setDownloading(undefined);
    setNotice("");
  }, [session, navigation]);
  useEffect(() => () => { navigation.advance(); }, [navigation]);
  const readError = useCallback(
    (e: unknown, fail: (s: string) => void, message: string, deniedMessage?: string) => {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
        if (e.status === 403) fail(deniedMessage ?? "لا تتوفر صلاحية عرض هذا المورد لهذا الحساب.");
      } else fail(message);
    },
    [handleScopedError],
  );
  // biome-ignore lint/correctness/useExhaustiveDependencies: Refresh deliberately reloads the current page.
  useEffect(() => {
    let live = true;
    setPageRead(null);
    setListError("");
    if (!active) return;
    void client
      .operatorServiceRequests(session, before)
      .then((p) => {
        if (live) setPageRead({ session, before, data: p });
      })
      .catch((e: unknown) => {
        if (live) readError(e, setListError, "تعذّر تحميل طلبات الخدمات.", "لا تتوفر صلاحية عرض طلبات الخدمات لهذا الحساب.");
      });
    return () => {
      live = false;
    };
  }, [client, session, active, before, refresh, readError]);
  // biome-ignore lint/correctness/useExhaustiveDependencies: Refresh deliberately reloads the selected request.
  useEffect(() => {
    let live = true;
    setDetailRead(null);
    setDetailError("");
    if (!active || selected === undefined) return;
    void client
      .operatorServiceRequest(session, selected)
      .then((r) => {
        if (live) setDetailRead({ session, data: r });
      })
      .catch((e: unknown) => {
        if (live) readError(e, setDetailError, "تعذّر تحميل تفاصيل الطلب.", "لا تتوفر صلاحية عرض تفاصيل هذا الطلب لهذا الحساب.");
      });
    return () => {
      live = false;
    };
  }, [client, session, active, selected, refresh, readError]);
  function open(id: number) {
    if (pending) return;
    navigation.advance();
    setSelected(id);
    setDraft(null);
    setReview(false);
    setNotice("");
  }
  function beginQuote(r: Request) {
    if (pending || !recovery.ready || recovery.items.length) return;
    navigation.advance();
    setRecovering(null);
    const q = r.quote;
    setDraft({
      session,
      request: r,
      amount: q ? (moneyInputText(q.amountMinor, q.currency) ?? "") : "",
      currency: q?.currency ?? "",
      scope: q?.scope ?? "",
      expiry: parcelQuoteTimeInput(q?.expiresAt),
    });
    setReview(false);
    setNotice("");
  }
  async function resume(c: ServiceCheckpoint) {
    if (c.kind !== "quote") return;
    const visit = navigation.advance();
    try {
      const r = await client.operatorServiceRequest(session, c.id);
      if (context.current.session !== session || !context.current.active || !navigation.isCurrent(visit)) return;
      if (r.revision !== c.revision) { await recovery.check(); return; }
      setSelected(r.id);
      setDetailRead({session, data: r});
      setRecovering(c);
      setDraft({session, request: r, amount: "", currency: "", scope: "", expiry: ""});
      setReview(false);
      setNotice("");
    } catch { if (navigation.isCurrent(visit)) await recovery.check(); }
  }
  function update(
    key: "amount" | "currency" | "scope" | "expiry",
    value: string,
  ) {
    navigation.advance();
    setDraft((d) => (d ? { ...d, [key]: value } : d));
  }
  async function prepare() {
    if (!draft) return;
    const visit = navigation.advance();
    const currency = draft.currency.trim().toUpperCase(),
      amountMinor = parseMoneyInput(draft.amount, currency);
    const expiresAt = parcelQuoteTimeInstant(draft.expiry),
      scope = draft.scope.trim();
    if (
      amountMinor === null ||
      !expiresAt ||
      (!recovering && Date.parse(expiresAt) <= Date.now()) ||
      !scope ||
      [...scope].length > 1000 ||
      /\p{Cc}/u.test(scope)
    ) {
      setNotice("أدخل مبلغًا وعملة ونطاقًا ووقت انتهاء صالحًا.");
      return;
    }
    const input: QuoteInput = {
      revision: draft.request.revision,
      requestId: recovering?.requestId ?? crypto.randomUUID(),
      amountMinor,
      currency,
      scope,
      expiresAt,
    };
    try {
      const checkpoint = recovering ? await quoteCheckpoint(draft.request.id, input) : null;
      if (!navigation.isCurrent(visit) || context.current.session !== session || !context.current.active) return;
      if (recovering && checkpoint?.digest !== recovering.digest) {
        setNotice("القيم لا تطابق العرض السابق. أعد إدخال القيم الأصلية تمامًا.");
        return;
      }
    } catch {
      if (navigation.isCurrent(visit) && context.current.session === session && context.current.active)
        setNotice("تعذّر التحقق الآمن من العرض.");
      return;
    }
    setPending({
      id: draft.request.id,
      input,
    });
    setNotice("");
    setSubmitted(false);
    setReview(true);
  }
  function backToDraft() {
    if (busy || submitted) return;
    navigation.advance();
    setPending(null);
    setReview(false);
    setNotice("");
  }
  async function send() {
    if (!pending || busy) return;
    const intent = pending,
      s = session;
    setBusy(true);
    setSubmitted(true);
    setNotice("");
    let checkpoint: QuoteCheckpoint | undefined;
    try {
      checkpoint = await quoteCheckpoint(intent.id, intent.input);
      if (recovering && checkpoint.digest !== recovering.digest) throw new Error("Changed recovery intent");
      saveCheckpoint(scope, checkpoint);
      await client.quoteOperatorServiceRequest(s, intent.id, intent.input);
      await recovery.complete(checkpoint);
      if (!same(s, intent.id)) return;
      setPending(null);
      setRecovering(null);
      setSubmitted(false);
      setDraft(null);
      setReview(false);
      setRefresh((n) => n + 1);
      setNotice("حُفظ العرض وأصبح متاحًا للعميل.");
    } catch (e) {
      if (!same(s, intent.id)) return;
      if (
        e instanceof ServiceError &&
        [400, 401, 403, 409, 404].includes(e.status)
      ) {
        if (checkpoint && e.status === 400) await recovery.complete(checkpoint);
        if (checkpoint && e.status === 409) {
          // An identical retry rejected at the unchanged revision cannot be applied.
          // If the revision advanced, retain the checkpoint for explicit review.
          try {
            if ((await inspect(checkpoint)).result === "retry") await recovery.complete(checkpoint);
          } catch { /* Keep the checkpoint until readback succeeds. */ }
        }
        await recovery.check();
        setPending(null);
        setRecovering(null);
        setSubmitted(false);
        setDraft(null);
        setReview(false);
        setRefresh((n) => n + 1);
        if (e.status === 401 || e.status === 403) {
          handleScopedError(e);
          if (e.status === 403) {
            setPageRead(null);
            setDetailRead(null);
            setDetailError("لا تتوفر صلاحية تعديل عرض السعر لهذا الحساب.");
          }
        } else setNotice("لم يُحفظ العرض. راجع الطلب المحدّث قبل المحاولة.");
      } else {
        setPending(null);
        setRecovering(null);
        setDraft(null);
        setReview(false);
        await recovery.check();
        setNotice(
          "لم تتأكد نتيجة الحفظ. راجع الطلب المحفوظ لاستعادته.",
        );
      }
    } finally {
      if (context.current.session === s) setBusy(false);
    }
  }
  async function download(documentId: number) {
    if (selected === undefined || downloading !== undefined) return;
    const id = selected,
      s = session;
    setDownloading(documentId);
    setNotice("");
    try {
      const blob = await client.readOperatorServiceDocument(s, id, documentId);
      if (!same(s, id)) return;
      const url = URL.createObjectURL(blob),
        link = document.createElement("a");
      link.href = url;
      link.download = `service-document-${documentId}.pdf`;
      link.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (e) {
      if (same(s, id)) readError(e, setNotice, "تعذّر تنزيل الوثيقة الخاصة.");
    } finally {
      if (context.current.session === s) setDownloading(undefined);
    }
  }
  const requiredReady =
    !!detail &&
    detail.policy.requiredDocumentKinds.every((k) =>
      detail.documents.some((d) => d.kind === k),
    );
  const quoteAllowed =
    !!detail &&
    ["requested", "quoted"].includes(detail.status) &&
    requiredReady;
  return (
    <Space orientation="vertical" size="large" style={{ width: "100%" }}>
      <ServiceRecoveryList {...recovery} onRetry={c => void resume(c)}/>
      {execution.error ? <Alert type="warning" showIcon title={execution.error}
        action={!execution.ready ? <Button onClick={execution.reload}>إعادة التحقق</Button> : undefined}/> : null}
      {execution.saved.map(command => {
        const conflict = execution.conflict?.command.commandId === command.commandId ? execution.conflict : null;
        return <Alert key={command.commandId} type="warning" showIcon
          title={`أمر تنفيذ غير محسوم للطلب #${command.id}`}
          description={conflict
            ? `الإصدار الحالي ${conflict.request.revision} · ${statusLabels[conflict.request.status]}`
            : "أعد إرسال الأمر نفسه للتحقق من إيصال التنفيذ."}
          action={conflict
            ? <Button loading={execution.busy} onClick={() => void execution.acknowledge()}>تأكيد مراجعة الإصدار الحالي</Button>
            : <Button loading={execution.busy} onClick={() => void execution.send(command)}>إعادة إرسال أمر التنفيذ نفسه</Button>}/>;
      })}
      <Card
        title="طلبات الخدمات"
        extra={
          <Button disabled={busy} onClick={() => setRefresh((n) => n + 1)}>
            تحديث الطلبات
          </Button>
        }
      >
        {listError ? (
          <Alert
            type="warning"
            title={listError}
            action={
              <Button onClick={() => setRefresh((n) => n + 1)}>
                إعادة المحاولة
              </Button>
            }
          />
        ) : null}
        <Table<Request>
          rowKey="id"
          dataSource={page?.items ?? []}
          loading={!page && !listError}
          pagination={false}
          scroll={{ x: "max-content" }}
          columns={[
            { title: "الطلب", dataIndex: "id", render: (id) => `#${id}` },
            { title: "الخدمة", render: (_, r) => r.policy.name },
            {
              title: "الحالة",
              render: (_, r) => <Tag>{statusLabels[r.status]}</Tag>,
            },
            {
              title: "الإجراء",
              render: (_, r) => (
                <Button disabled={!!pending} onClick={() => open(r.id)}>
                  عرض الطلب
                </Button>
              ),
            },
          ]}
        />
        <Space style={{ marginTop: 12 }}>
          <Button
            disabled={!history.length || !!pending}
            onClick={() => {
              navigation.advance();
              setBefore(history.at(-1));
              setHistory((h) => h.slice(0, -1));
            }}
          >
            الصفحة السابقة
          </Button>
          <Button
            disabled={!page?.more || !!pending}
            onClick={() => {
              const last = page?.items.at(-1);
              if (last) {
                navigation.advance();
                setHistory((h) => [...h, before]);
                setBefore(last.id);
              }
            }}
          >
            الطلبات الأقدم
          </Button>
        </Space>
      </Card>
      {notice && !draft ? <Alert type="info" title={notice} showIcon /> : null}
      {selected !== undefined ? (
        <Card
          title={`طلب الخدمة #${selected}`}
          extra={
            <Button disabled={!!pending} onClick={() => {
              navigation.advance();
              setSelected(undefined);
            }}>
              إغلاق التفاصيل
            </Button>
          }
        >
          {detailError ? (
            <Alert
              type="warning"
              title={detailError}
              action={
                <Button onClick={() => setRefresh((n) => n + 1)}>
                  إعادة المحاولة
                </Button>
              }
            />
          ) : !detail ? (
            <Typography.Text>جارٍ تحميل التفاصيل…</Typography.Text>
          ) : (
            <Space
              orientation="vertical"
              size="middle"
              style={{ width: "100%" }}
            >
              <Descriptions
                bordered
                size="small"
                column={1}
                items={[
                  {
                    key: "policy",
                    label: "الخدمة وإصدار السياسة",
                    children: `${detail.policy.name} · ${detail.policy.revision}`,
                  },
                  {
                    key: "status",
                    label: "الحالة",
                    children: statusLabels[detail.status],
                  },
                  {
                    key: "description",
                    label: "وصف الطلب",
                    children: detail.description,
                  },
                  {
                    key: "pickup",
                    label: "موقع البداية",
                    children: detail.pickupAddress
                      ? detail.pickupAddress +
                        " · " +
                        detail.pickupLatitude +
                        ", " +
                        detail.pickupLongitude
                      : "غير مطلوب",
                  },
                  {
                    key: "dropoff",
                    label: "موقع النهاية",
                    children: detail.dropoffAddress
                      ? detail.dropoffAddress +
                        " · " +
                        detail.dropoffLatitude +
                        ", " +
                        detail.dropoffLongitude
                      : "غير مطلوب",
                  },
                  {
                    key: "terms",
                    label: "شروط العرض",
                    children: detail.policy.quoteTerms,
                  },
                  {
                    key: "cancel",
                    label: "شروط الإلغاء",
                    children: detail.policy.cancellationTerms,
                  },
                  ...(detail.acceptedQuoteRevision === null ? [] : [{
                    key: "accepted", label: "إصدار العرض المقبول", children: detail.acceptedQuoteRevision,
                  }]),
                  ...(detail.executionStartedAt ? [{
                    key: "started", label: "بدء التنفيذ", children: parcelQuoteTimeLabel(detail.executionStartedAt),
                  }] : []),
                  ...(detail.executionCompletedAt ? [{
                    key: "completed", label: "اكتمال التنفيذ", children: parcelQuoteTimeLabel(detail.executionCompletedAt),
                  }] : []),
                ]}
              />
              <RouteMapPreview points={[
                { latitude: detail.pickupLatitude, longitude: detail.pickupLongitude, label: 'البداية' },
                { latitude: detail.dropoffLatitude, longitude: detail.dropoffLongitude, label: 'النهاية' },
              ]} />
              <Typography.Text strong>الوثائق الخاصة</Typography.Text>
              {detail.policy.requiredDocumentKinds.length ? (
                detail.policy.requiredDocumentKinds.map((kind) => {
                  const doc = detail.documents.find((d) => d.kind === kind);
                  return (
                    <Space key={kind}>
                      <Typography.Text>{kind}</Typography.Text>
                      {doc ? (
                        <Button
                          loading={downloading === doc.id}
                          onClick={() => void download(doc.id)}
                        >
                          تنزيل PDF
                        </Button>
                      ) : (
                        <Tag color="warning">لم تُرفق</Tag>
                      )}
                    </Space>
                  );
                })
              ) : (
                <Typography.Text type="secondary">
                  لا توجد وثائق مطلوبة.
                </Typography.Text>
              )}
              {detail.quote ? (
                <Alert
                  type="info"
                  title={
                    "العرض · " +
                    formatMoney(detail.quote.amountMinor, detail.quote.currency)
                  }
                  description={
                    detail.quote.scope +
                    " · ينتهي " +
                    parcelQuoteTimeLabel(detail.quote.expiresAt)
                  }
                />
              ) : null}
              {["requested", "quoted"].includes(detail.status) ? (
                <Button
                  type="primary"
                  disabled={!quoteAllowed || !!pending || !recovery.ready || recovery.items.length > 0}
                  onClick={() => beginQuote(detail)}
                >
                  {detail.quote ? "إصدار عرض جديد" : "إصدار عرض سعر"}
                </Button>
              ) : null}
              <ServiceCorrespondence client={client} session={session} scope={scope} id={detail.id}
                status={detail.status} onUnauthorized={onUnauthorized} onForbidden={onForbidden}
                onChanged={() => {
                  setNotice("تعذّر إرسال الرسالة. راجع حالة الطلب المحدّثة.");
                  setRefresh(n => n + 1);
                }}/>
              {executionAction(detail.status) ? (
                <Button type="primary"
                  disabled={!execution.ready || execution.busy || execution.saved.length > 0 ||
                    !recovery.ready || recovery.items.length > 0}
                  onClick={() => {
                    const action = executionAction(detail.status);
                    if (action) {
                      navigation.advance();
                      execution.begin(detail, action);
                    }
                  }}>
                  {detail.status === "accepted" ? "تسجيل بدء التنفيذ" : "تسجيل اكتمال التنفيذ"}
                </Button>
              ) : null}
            </Space>
          )}
        </Card>
      ) : null}
      <Modal
        title="تأكيد أمر تنفيذ الخدمة"
        open={!!execution.review}
        closable={!execution.busy}
        mask={{closable: false}}
        onCancel={() => { if (!execution.busy) execution.setReview(null); }}
        okText="تأكيد أمر التنفيذ"
        cancelText="إلغاء"
        confirmLoading={execution.busy}
        onOk={execution.confirm}
      >
        {execution.review ? <Space orientation="vertical">
          <Typography.Text>
            {execution.review.action === "start" ? "تأكيد بدء تنفيذ الخدمة" : "تأكيد اكتمال تنفيذ الخدمة"}
          </Typography.Text>
          <Typography.Text>
            طلب الخدمة #{execution.review.id} · الإصدار {execution.review.revision}
          </Typography.Text>
          <Typography.Text type="secondary">يسجّل هذا الإجراء إقرار المشغل على العرض المقبول.</Typography.Text>
        </Space> : null}
      </Modal>
      <Modal
        title="إعداد عرض الخدمة"
        open={active && draft?.session === session && !review}
        onCancel={() => {
          navigation.advance();
          setDraft(null);
          setRecovering(null);
          setNotice("");
        }}
        footer={
          <Space>
            <Button onClick={() => {
              navigation.advance();
              setDraft(null); setRecovering(null);
            }}>إلغاء</Button>
            <Button type="primary" onClick={prepare}>
              مراجعة العرض
            </Button>
          </Space>
        }
      >
        {draft ? (
          <Form layout="vertical">
            {notice ? <Alert type="warning" title={notice} /> : null}
            <Form.Item label="العملة" htmlFor="service-quote-currency">
              <Input
                id="service-quote-currency"
                value={draft.currency}
                maxLength={3}
                onChange={(e) =>
                  update("currency", e.target.value.toUpperCase())
                }
              />
            </Form.Item>
            <Form.Item label="المبلغ" htmlFor="service-quote-amount">
              <Input
                id="service-quote-amount"
                inputMode="decimal"
                value={draft.amount}
                onChange={(e) => update("amount", e.target.value)}
              />
            </Form.Item>
            <Form.Item label="نطاق العرض" htmlFor="service-quote-scope">
              <Input
                id="service-quote-scope"
                maxLength={1000}
                value={draft.scope}
                onChange={(e) => update("scope", e.target.value)}
              />
            </Form.Item>
            <Form.Item
              label="انتهاء العرض بتوقيت اليمن"
              htmlFor="service-quote-expiry"
            >
              <Input
                id="service-quote-expiry"
                type="datetime-local"
                value={draft.expiry}
                onChange={(e) => update("expiry", e.target.value)}
              />
            </Form.Item>
          </Form>
        ) : null}
      </Modal>
      <Modal
        title="تأكيد إصدار العرض"
        open={active && draft?.session === session && review && !!pending}
        closable={!submitted}
        mask={{ closable: false }}
        onCancel={backToDraft}
        footer={
          pending ? (
            <Space>
              {!submitted ? (
                <Button onClick={backToDraft}>رجوع للتعديل</Button>
              ) : null}
              <Button type="primary" loading={busy} onClick={() => void send()}>
                {submitted ? "إعادة محاولة العرض نفسه" : "تأكيد إصدار العرض"}
              </Button>
            </Space>
          ) : null
        }
      >
        {pending ? (
          <Space orientation="vertical">
            <Typography.Text strong>
              {formatMoney(pending.input.amountMinor, pending.input.currency)}
            </Typography.Text>
            <Typography.Text>{pending.input.scope}</Typography.Text>
            <Typography.Text>
              ينتهي {parcelQuoteTimeLabel(pending.input.expiresAt)}
            </Typography.Text>
            {notice ? (
              <Alert type="warning" title={notice} />
            ) : submitted && !busy ? (
              <Alert
                type="warning"
                title="تحقق من نتيجة العرض بإعادة محاولة الطلب نفسه."
              />
            ) : null}
          </Space>
        ) : null}
      </Modal>
    </Space>
  );
}
