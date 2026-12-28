import { useCallback, useEffect, useState } from "react";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import {
  ServiceError,
  formatMoney,
  parseIntegerInput,
  type DraftOrder,
  type ProductClient as Client,
  type Session,
} from "@bthwani/api-client";

const statusLabels: Record<DraftOrder["status"], string> = {
  open: "مفتوحة (بانتظار مراجعة العميل)",
  expired: "منتهية الصلاحية",
  cancelled: "ملغاة",
  converted: "تم تحويلها إلى طلب",
};

const statusTone: Record<
  DraftOrder["status"],
  "warning" | "neutral" | "success"
> = {
  open: "warning",
  expired: "neutral",
  cancelled: "neutral",
  converted: "success",
};

type Props = {
  client: Client;
  session: Session;
  storeId: number;
  disabled?: boolean;
};

export function DraftOrdersPanel({ client, session, storeId, disabled }: Props) {
  const [drafts, setDrafts] = useState<DraftOrder[]>([]);
  const [loading, setLoading] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [itemIdText, setItemIdText] = useState("");
  const [qtyText, setQtyText] = useState("1");
  const [note, setNote] = useState("");
  const [ttlText, setTtlText] = useState("24");

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const next = await client.listStoreDraftOrders(session, storeId);
      setDrafts(next);
    } catch {
      setError("تعذر تحميل مسودات الطلبات.");
    } finally {
      setLoading(false);
    }
  }, [client, session, storeId]);

  useEffect(() => {
    void load();
  }, [load]);

  async function createDraft() {
    const itemId = parseIntegerInput(itemIdText, 1, Number.MAX_SAFE_INTEGER);
    const quantity = parseIntegerInput(qtyText, 1, 99);
    const ttlHours = parseIntegerInput(ttlText, 1, 168);
    if (itemId === null || quantity === null || ttlHours === null) {
      setError("أدخل رقم عرض صالحًا وكمية بين 1 و99 ومدة صلاحية بين 1 و168 ساعة.");
      return;
    }
    setSubmitting(true);
    setError(null);
    setNotice(null);
    try {
      const created = await client.createStoreDraftOrder(session, storeId, {
        items: [{ itemId, quantity }],
        ...(note.trim() ? { note: note.trim() } : {}),
        ttlHours,
      });
      setItemIdText("");
      setQtyText("1");
      setNote("");
      setNotice(
        `تم إنشاء مسودة الطلب #${created.id} — رابط المراجعة: ${created.reviewPath} (دون حجز مخزون أو مال).`,
      );
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 404) {
        setError("العرض غير موجود أو غير متاح في هذا المتجر.");
      } else {
        setError("تعذر إنشاء مسودة الطلب.");
      }
    } finally {
      setSubmitting(false);
    }
  }

  async function cancelDraft(draft: DraftOrder) {
    setSubmitting(true);
    setError(null);
    setNotice(null);
    try {
      await client.cancelStoreDraftOrder(
        session,
        storeId,
        draft.id,
        draft.revision,
      );
      await load();
    } catch {
      setError("تعذر إلغاء المسودة؛ حدّث القائمة وحاول مجددًا.");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <Card>
      <Stack gap="sm">
        <SectionTitle>مسودات الطلبات اليدوية (Draft Orders)</SectionTitle>
        <Banner tone="info">
          لا تحجز المسودة أي مخزون أو مال قبل موافقة العميل وتأكيده عبر رابط المراجعة.
        </Banner>
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning">{error}</Banner> : null}
        <Row gap="sm" flexWrap="wrap">
          <Field
            aria-label="رقم العرض للمسودة"
            placeholder="رقم العرض"
            keyboardType="numeric"
            value={itemIdText}
            onChangeText={setItemIdText}
            disabled={disabled || submitting}
          />
          <Field
            aria-label="الكمية للمسودة"
            placeholder="الكمية (1-99)"
            keyboardType="numeric"
            value={qtyText}
            onChangeText={setQtyText}
            disabled={disabled || submitting}
          />
          <Field
            aria-label="مدة صلاحية المسودة بالساعات"
            placeholder="الصلاحية (ساعات)"
            keyboardType="numeric"
            value={ttlText}
            onChangeText={setTtlText}
            disabled={disabled || submitting}
          />
        </Row>
        <Field
          aria-label="ملاحظة للمسودة"
          placeholder="ملاحظة اختيارية للعميل"
          value={note}
          onChangeText={setNote}
          disabled={disabled || submitting}
        />
        <Row gap="sm" flexWrap="wrap">
          <Button
            disabled={disabled || submitting}
            onPress={() => void createDraft()}
          >
            إنشاء مسودة طلب ورابط مراجعة
          </Button>
          <Button
            variant="secondary"
            disabled={disabled || loading}
            onPress={() => void load()}
          >
            تحديث المسودات
          </Button>
        </Row>
        {drafts.length === 0 ? (
          <Body color="muted">لا توجد مسودات طلبات حاليًا.</Body>
        ) : (
          <Stack gap="xs">
            {drafts.map((draft) => (
              <Card key={draft.id}>
                <Stack gap="xs">
                  <Row gap="sm" alignItems="center" flexWrap="wrap">
                    <Body>مسودة #{draft.id}</Body>
                    <Badge tone={statusTone[draft.status]}>
                      {statusLabels[draft.status]}
                    </Badge>
                    <Body>{formatMoney(draft.subtotalMinor, draft.currency)}</Body>
                  </Row>
                  <Body color="muted">رابط المراجعة: {draft.reviewPath}</Body>
                  {draft.convertedOrderId ? (
                    <Body>تم تحويلها إلى الطلب #{draft.convertedOrderId}</Body>
                  ) : null}
                  {draft.status === "open" ? (
                    <Button
                      variant="secondary"
                      disabled={disabled || submitting}
                      onPress={() => void cancelDraft(draft)}
                    >
                      إلغاء المسودة
                    </Button>
                  ) : null}
                </Stack>
              </Card>
            ))}
          </Stack>
        )}
      </Stack>
    </Card>
  );
}
