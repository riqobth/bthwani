import { useEffect, useRef, useState } from "react";
import { Alert, Button, Input, Select, Space, Tag, Typography } from "antd";
import { formatProductDateTime } from "@bthwani/ui/shared/product-date-time";
import {
  ServiceError,
  type CaptainAppeal,
  type CaptainAppealPage,
  type CaptainAppealState,
  type productClient,
  type Session,
} from "@bthwani/api-client";
import {useOperatorScopedAccess} from "../session/useOperatorScopedAccess";

const STATE_LABELS: Record<CaptainAppealState, string> = {
  submitted: "مُرسل",
  under_review: "قيد المراجعة",
  upheld: "مؤيَّد (القرار الأصلي ثابت)",
  overturned: "مقبول (تم تعديل الأثر)",
};

const TARGET_LABELS: Record<CaptainAppeal["targetType"], string> = {
  rating: "تقييم",
  decision: "قرار تشغيلي",
  delivery_review: "مراجعة توصيل",
  ride_decision: "قرار رحلة",
};

export function CaptainAppealsPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}) {
  const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
  const [page, setPage] = useState<CaptainAppealPage>();
  const [stateFilter, setStateFilter] = useState<CaptainAppealState | undefined>();
  const [version, setVersion] = useState(0);
  const [loadingMore, setLoadingMore] = useState(false);
  const readGeneration = useRef(0);
  const [error, setError] = useState("");
  const [busyId, setBusyId] = useState<number>();
  const [notes, setNotes] = useState<Record<number, string>>({});

  // biome-ignore lint/correctness/useExhaustiveDependencies: version triggers refresh.
  useEffect(() => {
    let live = true;
    readGeneration.current++;
    setLoadingMore(false);
    setPage(undefined);
    setError("");
    void client
      .listOperatorCaptainAppeals(session, stateFilter ? { state: stateFilter } : undefined)
      .then((p) => {
        if (live) setPage(p);
      })
      .catch((e) => {
        if (!live) return;
        if (e instanceof ServiceError && e.status === 403) {
          setPage(undefined);
          handleScopedError(e);
          setError("لا تتوفر صلاحية عرض اعتراضات الكباتن.");
          return;
        }
        if (e instanceof ServiceError && e.status === 401) {
          onUnauthorized();
          return;
        }
        setError("تعذّر تحميل اعتراضات الكباتن.");
      });
    return () => {
      live = false;
      readGeneration.current++;
    };
  }, [client, session, stateFilter, version, onUnauthorized, handleScopedError]);

  async function loadMore() {
    const before = page?.items.at(-1)?.id;
    if (!before || loadingMore) return;
    const generation = readGeneration.current;
    setLoadingMore(true);
    try {
      const next = await client.listOperatorCaptainAppeals(session, { before, ...(stateFilter ? { state: stateFilter } : {}) });
      if (generation === readGeneration.current) {
        setPage(previous => previous ? { items: [...previous.items, ...next.items], more: next.more } : next);
      }
    } catch (err) {
      if (generation !== readGeneration.current) return;
      if (err instanceof ServiceError && err.status === 401) onUnauthorized();
      else setError("تعذّر تحميل المزيد من الاعتراضات.");
    } finally {
      if (generation === readGeneration.current) setLoadingMore(false);
    }
  }

  async function review(
    appealId: number,
    nextState: "under_review" | "upheld" | "overturned",
  ) {
    const note = notes[appealId]?.trim();
    if (nextState !== "under_review" && !note) {
      setError("يجب إدخال ملاحظة النتيجة قبل تأييد الاعتراض أو قبوله.");
      return;
    }
    setBusyId(appealId);
    setError("");
    try {
      await client.reviewOperatorCaptainAppeal(session, appealId, {
        state: nextState,
        ...(nextState === "under_review" ? {} : { outcomeNote: note }),
      });
      setVersion((v) => v + 1);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 401) {
        onUnauthorized();
        return;
      }
      setError("تعذّر تحديث حالة الاعتراض.");
    } finally {
      setBusyId(undefined);
    }
  }

  return (
    <section aria-label="اعتراضات الكباتن">
      <Typography.Title level={4}>اعتراضات الكباتن (مع حفظ القرار الأصلي)</Typography.Title>
      <Space orientation="vertical" size="small" style={{ width: "100%" }}>
        <Space wrap>
          <Select<CaptainAppealState | "all">
            aria-label="تصفية حالة الاعتراض"
            value={stateFilter ?? "all"}
            onChange={(val) => setStateFilter(val === "all" ? undefined : val)}
            options={[
              { value: "all", label: "الكل" },
              { value: "submitted", label: "مُرسل" },
              { value: "under_review", label: "قيد المراجعة" },
              { value: "upheld", label: "مؤيَّد" },
              { value: "overturned", label: "مقبول" },
            ]}
            style={{ minWidth: 160 }}
          />
          <Button onClick={() => setVersion((v) => v + 1)}>تحديث الاعتراضات</Button>
        </Space>
        {error ? <Alert type="error" title={error} /> : null}
        {!page ? null : page.items.length === 0 ? (
          <Typography.Text type="secondary">لا توجد اعتراضات مطابقة.</Typography.Text>
        ) : (
          page.items.map((item) => {
            const isOpen = item.state === "submitted" || item.state === "under_review";
            return (
              <div
                key={item.id}
                style={{
                  border: "1px solid var(--ant-color-border)",
                  borderRadius: 8,
                  padding: 12,
                }}
              >
                <Space orientation="vertical" size={4} style={{ width: "100%" }}>
                  <Space wrap>
                    <Typography.Text strong>
                      اعتراض #{item.id} · {TARGET_LABELS[item.targetType]} ({item.targetRef})
                    </Typography.Text>
                    <Tag>{STATE_LABELS[item.state]}</Tag>
                    <Typography.Text type="secondary">
                      {formatProductDateTime(item.createdAt)}
                    </Typography.Text>
                  </Space>
                  <Typography.Text>
                    <strong>القرار الأصلي (محفوظ):</strong> {item.originalDecision}
                  </Typography.Text>
                  <Typography.Text>
                    <strong>سبب الاعتراض:</strong> {item.reason}
                  </Typography.Text>
                  {item.outcomeNote ? (
                    <Typography.Text type="secondary">
                      <strong>نتيجة المراجعة:</strong> {item.outcomeNote}
                    </Typography.Text>
                  ) : null}
                  {isOpen ? (
                    <Space orientation="vertical" size={6} style={{ width: "100%", marginTop: 6 }}>
                      <Input.TextArea
                        aria-label={`ملاحظة النتيجة للاعتراض ${item.id}`}
                        placeholder="أدخل ملاحظة النتيجة (مطلوبة عند التأييد أو القبول)"
                        rows={2}
                        maxLength={1000}
                        value={notes[item.id] ?? ""}
                        onChange={(e) =>
                          setNotes((prev) => ({ ...prev, [item.id]: e.target.value }))
                        }
                      />
                      <Space wrap>
                        {item.state === "submitted" ? (
                          <Button
                            loading={busyId === item.id}
                            onClick={() => void review(item.id, "under_review")}
                          >
                            بدء المراجعة
                          </Button>
                        ) : null}
                        <Button
                          loading={busyId === item.id}
                          onClick={() => void review(item.id, "upheld")}
                        >
                          تأييد القرار الأصلي
                        </Button>
                        <Button
                          type="primary"
                          loading={busyId === item.id}
                          onClick={() => void review(item.id, "overturned")}
                        >
                          قبول الاعتراض
                        </Button>
                      </Space>
                    </Space>
                  ) : null}
                </Space>
              </div>
            );
          })
        )}
        {page?.more && page.items.length > 0 ? <Button loading={loadingMore} onClick={() => void loadMore()}>تحميل المزيد</Button> : null}
      </Space>
    </section>
  );
}
