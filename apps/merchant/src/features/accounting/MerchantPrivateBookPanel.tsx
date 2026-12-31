import { useCallback, useEffect, useState } from "react";
import {
  ServiceError,
  formatMoney,
  type AccountingBookSummary,
  type AccountingEntry,
  type AccountingEntryKind,
  type Session,
  type productClient,
} from "@bthwani/api-client";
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
  Title,
} from "@bthwani/ui/components";

const ENTRY_LABELS: Record<AccountingEntryKind, string> = {
  sale_invoice: "فاتورة مبيعات",
  supplier_bill: "فاتورة مورد",
  receipt: "قبض",
  payment: "صرف",
  expense: "مصروف",
  wage_accrual: "استحقاق أجر",
  wage_payment: "دفعة أجر",
  advance: "سلفة",
  opening_balance: "رصيد افتتاحي",
  transfer: "تحويل داخلي",
  reversal: "قيد عكسي",
};

export function MerchantPrivateBookPanel({
  client,
  session,
  active = true,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  active?: boolean;
}) {
  const [currency] = useState("YER");
  const [period] = useState(() => new Date().toISOString().slice(0, 7));
  const [summary, setSummary] = useState<AccountingBookSummary | null>(null);
  const [entries, setEntries] = useState<AccountingEntry[]>([]);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  const [entryKind, setEntryKind] = useState<Exclude<AccountingEntryKind, "reversal">>("sale_invoice");
  const [amountMinor, setAmountMinor] = useState("");
  const [entryDate, setEntryDate] = useState(() => new Date().toISOString().slice(0, 10));
  const [description, setDescription] = useState("");

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [sum, page] = await Promise.all([
        client.getMyAccountingSummary(session, { currency, period }),
        client.listMyAccountingEntries(session, { currency, period }),
      ]);
      setSummary(sum);
      setEntries(page.items);
    } catch {
      setError("تعذر تحميل دفترك الخاص.");
    } finally {
      setLoading(false);
    }
  }, [client, currency, period, session]);

  useEffect(() => {
    if (active) void load();
  }, [active, load]);

  const submitEntry = async () => {
    const amount = Number(amountMinor.trim());
    if (!Number.isInteger(amount) || amount <= 0) {
      setError("أدخل مبلغًا صحيحًا أكبر من صفر.");
      return;
    }
    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      const direction =
        entryKind === "sale_invoice" || entryKind === "receipt" ? "debit" : "credit";
      await client.postMyAccountingEntry(session, {
        commandId: crypto.randomUUID(),
        entryKind,
        direction,
        entryDate: entryDate.trim(),
        amountMinor: amount,
        currency,
        description: description.trim(),
      });
      setAmountMinor("");
      setDescription("");
      setMessage("تم حفظ القيد في دفترك الخاص.");
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setError("تم تنفيذ هذا الطلب مسبقًا بتفاصيل مختلفة.");
      } else {
        setError("تعذر تسجيل القيد.");
      }
    } finally {
      setBusy(false);
    }
  };

  const reverseEntry = async (id: number) => {
    setBusy(true);
    setError(null);
    try {
      await client.reverseMyAccountingEntry(session, id, {
        commandId: crypto.randomUUID(),
        currency,
        reason: "تصحيح في دفتري",
      });
      setMessage("تم إنشاء قيد عكسي مرتبط.");
      await load();
    } catch {
      setError("تعذر عكس القيد.");
    } finally {
      setBusy(false);
    }
  };

  const totals = summary?.totalsByCurrency[0];

  return (
    <Stack gap="md" testID="merchant-private-book-panel">
      <SectionTitle>دفتري الخاص ({period})</SectionTitle>
      <Banner tone="info">
        مرتبط بحسابك الشخصي فقط — لا يمكن للمشغل أو موظفي المتجر أو منح الدعم الاطلاع عليه، ولا يحرّك أموال المنصة.
      </Banner>
      {summary && summary.missingOpeningBalances > 0 ? (
        <Banner tone="warning">
          يوجد {summary.missingOpeningBalances} صندوق بدون رصيد افتتاحي مؤكد.
        </Banner>
      ) : null}
      {error ? <Banner tone="danger" role="alert">{error}</Banner> : null}
      {message ? <Banner tone="success" role="status">{message}</Banner> : null}

      <Card>
        <Stack gap="xs">
          <Row justifyContent="space-between" alignItems="center">
            <Title>ملخص الفترة ({currency})</Title>
            <Button variant="secondary" disabled={loading} onPress={() => void load()}>
              {loading ? "جارٍ التحديث..." : "تحديث"}
            </Button>
          </Row>
          {totals ? (
            <Body>
              مبيعات: {formatMoney(totals.salesMinor, totals.currency)} • مقبوضات:{" "}
              {formatMoney(totals.receiptsMinor, totals.currency)} • مصروفات وأجور:{" "}
              {formatMoney(totals.expensesMinor, totals.currency)} • صافي:{" "}
              {formatMoney(totals.netPeriodMinor, totals.currency)}
            </Body>
          ) : (
            <Body color="muted">لا توجد قيود مسجلة في هذه الفترة بعد.</Body>
          )}
        </Stack>
      </Card>

      <Card>
        <Stack gap="sm">
          <Title>تسجيل حركة سريعة</Title>
          <Row gap="sm" flexWrap="wrap">
            {(["sale_invoice", "receipt", "expense", "payment", "transfer"] as const).map((k) => (
              <Button
                key={k}
                variant={entryKind === k ? "tonal" : "secondary"}
                selected={entryKind === k}
                onPress={() => setEntryKind(k)}
              >
                {ENTRY_LABELS[k]}
              </Button>
            ))}
          </Row>
          <Field label={`المبلغ (${currency})`} value={amountMinor} onChangeText={setAmountMinor} />
          <Field label="التاريخ (YYYY-MM-DD)" value={entryDate} onChangeText={setEntryDate} />
          <Field label="الوصف" value={description} onChangeText={setDescription} />
          <Button disabled={busy} onPress={() => void submitEntry()}>
            {busy ? "جارٍ الترحيل..." : "حفظ القيد"}
          </Button>
        </Stack>
      </Card>

      <Card>
        <Stack gap="sm">
          <Title>القيود ({entries.length})</Title>
          {entries.length === 0 ? (
            <Body color="muted">دفترك فارغ حاليًا.</Body>
          ) : (
            entries.map((e) => (
              <Card key={e.id}>
                <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
                  <Stack gap="xs">
                    <Title>
                      {ENTRY_LABELS[e.entryKind]} — {formatMoney(e.amountMinor, e.currency)}
                    </Title>
                    <Body color="muted">
                      {e.entryDate} {e.description ? `• ${e.description}` : ""}
                    </Body>
                  </Stack>
                  <Row gap="sm" alignItems="center">
                    {e.reversedByEntryId ? (
                      <Badge tone="neutral">معكوس #{e.reversedByEntryId}</Badge>
                    ) : e.entryKind === "reversal" ? (
                      <Badge tone="neutral">عكس #{e.reversesEntryId}</Badge>
                    ) : (
                      <Button variant="secondary" disabled={busy} onPress={() => void reverseEntry(e.id)}>
                        عكس القيد
                      </Button>
                    )}
                  </Row>
                </Row>
              </Card>
            ))
          )}
        </Stack>
      </Card>
    </Stack>
  );
}
