import { useCallback, useEffect, useMemo, useState } from "react";
import { Platform } from "react-native";
import { createCommandSlot, nativeCommandEnvironment } from "../../commands/command-slot";
import { nativeCommandStorage, webCommandStorage } from "../../commands/command-storage";
import { merchantRequestId } from "../../commands/request-id";
import {
  ServiceError,
  isDefiniteWriteRejection,
  formatMoney,
  type AccountingAllocation,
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

interface PendingDraft {
  ownerKey: string;
  commandId: string;
  entryKind: Exclude<AccountingEntryKind, "reversal">;
  amountMinor: string;
  entryDate: string;
  description: string;
  partyId?: number;
}

interface PendingAllocation {
  ownerKey: string;
  commandId: string;
  invoiceEntryId: number;
  paymentEntryId: number;
  amountMinor: number;
}

interface PendingParty {
  ownerKey: string;
  commandId: string;
  name: string;
  kind: "customer" | "supplier";
}

function partySlot(ownerKey: string) {
  if (!/^[a-f0-9]{64}$/.test(ownerKey)) return null;
  try {
    return createCommandSlot<PendingParty>({
      prefix: "bthwani.merchant.accounting.v2.", scope: ownerKey, entityKey: "party",
      storage: Platform.OS === "web" ? webCommandStorage : nativeCommandStorage,
      environment: Platform.OS === "web" ? undefined : nativeCommandEnvironment(
        process.env.EXPO_PUBLIC_API_URL ?? "", process.env.EXPO_PUBLIC_IDENTITY_URL ?? ""),
      validate: (value): value is PendingParty => {
        if (!value || typeof value !== "object") return false;
        const d = value as PendingParty;
        return d.ownerKey === ownerKey && typeof d.commandId === "string" &&
          /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(d.commandId) &&
          typeof d.name === "string" && d.name.length > 0 && d.name.length <= 120 &&
          (d.kind === "customer" || d.kind === "supplier");
      },
      requestId: d => d.commandId,
    });
  } catch { return null; }
}

function allocationSlot(ownerKey: string) {
  if (!/^[a-f0-9]{64}$/.test(ownerKey)) return null;
  try {
    return createCommandSlot<PendingAllocation>({
      prefix: "bthwani.merchant.accounting.v2.", scope: ownerKey, entityKey: "allocation",
      storage: Platform.OS === "web" ? webCommandStorage : nativeCommandStorage,
      environment: Platform.OS === "web" ? undefined : nativeCommandEnvironment(
        process.env.EXPO_PUBLIC_API_URL ?? "", process.env.EXPO_PUBLIC_IDENTITY_URL ?? ""),
      validate: (value): value is PendingAllocation => {
        if (!value || typeof value !== "object") return false;
        const d = value as PendingAllocation;
        return d.ownerKey === ownerKey && typeof d.commandId === "string" &&
          /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(d.commandId) &&
          [d.invoiceEntryId, d.paymentEntryId, d.amountMinor].every(n => Number.isSafeInteger(n) && n > 0);
      },
      requestId: d => d.commandId,
    });
  } catch { return null; }
}

function accountingDraftSlot(ownerKey: string) {
  if (!/^[a-f0-9]{64}$/.test(ownerKey)) return null;
  try {
    return createCommandSlot<PendingDraft>({
      prefix: "bthwani.merchant.accounting.v2.", scope: ownerKey, entityKey: "entry",
      storage: Platform.OS === "web" ? webCommandStorage : nativeCommandStorage,
      environment: Platform.OS === "web" ? undefined : nativeCommandEnvironment(
        process.env.EXPO_PUBLIC_API_URL ?? "", process.env.EXPO_PUBLIC_IDENTITY_URL ?? ""),
      validate: (value): value is PendingDraft => {
        if (!value || typeof value !== "object") return false;
        const d = value as PendingDraft;
        return d.ownerKey === ownerKey && typeof d.commandId === "string" &&
          /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(d.commandId) &&
          Object.hasOwn(ENTRY_LABELS, d.entryKind) && d.entryKind !== ("reversal" as string) &&
          typeof d.amountMinor === "string" && Number.isSafeInteger(Number(d.amountMinor)) && Number(d.amountMinor) > 0 &&
          typeof d.entryDate === "string" && typeof d.description === "string" &&
          (d.partyId === undefined || Number.isSafeInteger(d.partyId) && d.partyId > 0);
      },
      requestId: (draft) => draft.commandId,
    });
  } catch { return null; }
}

export function MerchantPrivateBookPanel({
  client,
  session,
  ownerKey,
  active = true,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  ownerKey: string;
  active?: boolean;
}) {
  const [currency] = useState("YER");
  const [period] = useState(() => new Date().toISOString().slice(0, 7));
  const [summary, setSummary] = useState<AccountingBookSummary | null>(null);
  const [entries, setEntries] = useState<AccountingEntry[]>([]);
  const [allocations, setAllocations] = useState<AccountingAllocation[]>([]);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  const [entryKind, setEntryKind] = useState<Exclude<AccountingEntryKind, "reversal">>("sale_invoice");
  const [amountMinor, setAmountMinor] = useState("");
  const [entryDate, setEntryDate] = useState(() => new Date().toISOString().slice(0, 10));
  const [description, setDescription] = useState("");
  const [partyId, setPartyId] = useState<number | undefined>();
  const [partyName, setPartyName] = useState("");
  const [partyKind, setPartyKind] = useState<"customer" | "supplier">("customer");
  const slot = useMemo(() => accountingDraftSlot(ownerKey), [ownerKey]);
  const allocSlot = useMemo(() => allocationSlot(ownerKey), [ownerKey]);
  const partiesSlot = useMemo(() => partySlot(ownerKey), [ownerKey]);
  const [pendingAllocation, setPendingAllocation] = useState<PendingAllocation | "unavailable" | null>(
    () => allocSlot?.read() ?? (allocSlot ? null : "unavailable"));
  const [pendingParty, setPendingParty] = useState<PendingParty | "unavailable" | null>(
    () => partiesSlot?.read() ?? (partiesSlot ? null : "unavailable"));
  const [pendingDraft, setPendingDraft] = useState<PendingDraft | "unavailable" | null>(() => slot?.read() ?? (slot ? null : "unavailable"));

  // Single-document share preview (never exposes other entries or books)
  const [previewEntry, setPreviewEntry] = useState<AccountingEntry | null>(null);

  // Quick allocation form
  const [allocInvoiceId, setAllocInvoiceId] = useState("");
  const [allocPaymentId, setAllocPaymentId] = useState("");
  const [allocAmount, setAllocAmount] = useState("");

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [sum, page, alloc] = await Promise.all([
        client.getMyAccountingSummary(session, { currency, period }),
        client.listMyAccountingEntries(session, { currency, period }),
        client.listMyAccountingAllocations(session, { currency }),
      ]);
      setSummary(sum);
      setEntries(page.items);
      setAllocations(alloc.items);
    } catch {
      setError("تعذر تحميل دفترك الخاص.");
    } finally {
      setLoading(false);
    }
  }, [client, currency, period, session]);

  useEffect(() => {
    if (active) void load();
  }, [active, load]);

  const submitEntry = async (retryDraft?: PendingDraft) => {
    const amtText = retryDraft ? retryDraft.amountMinor : amountMinor.trim();
    const amount = Number(amtText);
    if (!Number.isSafeInteger(amount) || amount <= 0) {
      setError("أدخل مبلغًا صحيحًا أكبر من صفر.");
      return;
    }
    const kind = retryDraft ? retryDraft.entryKind : entryKind;
    const dateVal = (retryDraft ? retryDraft.entryDate : entryDate).trim();
    const descVal = (retryDraft ? retryDraft.description : description).trim();
    if (!slot) return;
    const saved = slot.read();
    if (retryDraft ? !saved || saved === "unavailable" || saved.commandId !== retryDraft.commandId : saved !== null) return;
    const commandId = retryDraft ? retryDraft.commandId : merchantRequestId();
    const draft: PendingDraft = {
      ownerKey,
      commandId,
      entryKind: kind,
      amountMinor: String(amount),
      entryDate: dateVal,
      description: descVal,
      partyId: retryDraft ? retryDraft.partyId : partyId,
    };
    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      if (!retryDraft && !slot.write(draft)) throw new Error("Accounting command was not saved");
      setPendingDraft(draft);
      const direction =
        kind === "sale_invoice" || kind === "receipt" ? "debit" : "credit";
      await client.postMyAccountingEntry(session, {
        commandId,
        entryKind: kind,
        direction,
        entryDate: dateVal,
        amountMinor: amount,
        currency,
        description: descVal,
        partyId: draft.partyId,
      });
      slot.remove(commandId);
      setPendingDraft(slot.read());
      setAmountMinor("");
      setDescription("");
      setMessage("تم حفظ القيد في دفترك الخاص.");
      await load();
    } catch (err) {
      if (!retryDraft && isDefiniteWriteRejection(err)) {
        slot.remove(commandId);
        setPendingDraft(slot.read());
      }
      if (err instanceof ServiceError && err.status === 409) {
        setError("تم تنفيذ هذا الطلب مسبقًا بتفاصيل مختلفة.");
      } else {
        setError("تعذر تأكيد الحفظ — المسودة محفوظة محليًا لإعادة المحاولة بنفس معرّف الأمر.");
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
        commandId: merchantRequestId(),
        currency,
        reason: "تصحيح في دفتري",
      });
      setMessage("تم إنشاء قيد عكسي مرتبط.");
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setError("لا يمكن عكس قيد عليه تخصيصات نشطة — فك التخصيص أولًا.");
      } else {
        setError("تعذر عكس القيد.");
      }
    } finally {
      setBusy(false);
    }
  };

  const submitParty = async (retry?: PendingParty) => {
    if (!partiesSlot || busy) return;
    const saved = partiesSlot.read();
    if (retry ? !saved || saved === "unavailable" || saved.commandId !== retry.commandId : saved !== null) return;
    const draft: PendingParty = retry ?? {
      ownerKey, commandId: merchantRequestId(), name: partyName.trim(), kind: partyKind,
    };
    if (!draft.name || draft.name.length > 120) return;
    if (!retry && !partiesSlot.write(draft)) { setError("تعذر حفظ محاولة إضافة الطرف."); return; }
    setPendingParty(draft);
    setBusy(true);
    setError(null);
    try {
      const party = await client.createMyAccountingParty(session, {
        commandId: draft.commandId, name: draft.name, kind: draft.kind, currency,
      });
      partiesSlot.remove(draft.commandId);
      setPendingParty(partiesSlot.read());
      setPartyId(party.id);
      setPartyName("");
      await load();
    } catch (err) {
      if (isDefiniteWriteRejection(err)) {
        partiesSlot.remove(draft.commandId);
        setPendingParty(partiesSlot.read());
        setError("تعذر إضافة الطرف.");
      } else setError("لم تتأكد إضافة الطرف. أعد محاولة الطلب المحفوظ.");
    } finally { setBusy(false); }
  };

  const submitAllocation = async (retry?: PendingAllocation) => {
    const invId = retry?.invoiceEntryId ?? Number(allocInvoiceId.trim());
    const payId = retry?.paymentEntryId ?? Number(allocPaymentId.trim());
    const amt = retry?.amountMinor ?? Number(allocAmount.trim());
    if (!Number.isSafeInteger(invId) || invId < 1 || !Number.isSafeInteger(payId) || payId < 1 || !Number.isSafeInteger(amt) || amt <= 0) {
      setError("أدخل معرّف الفاتورة والدفعة والمبلغ بشكل صحيح.");
      return;
    }
    if (!allocSlot || busy) return;
    const saved = allocSlot.read();
    if (retry ? !saved || saved === "unavailable" || saved.commandId !== retry.commandId : saved !== null) return;
    const draft: PendingAllocation = retry ?? {
      ownerKey, commandId: merchantRequestId(), invoiceEntryId: invId, paymentEntryId: payId, amountMinor: amt,
    };
    if (!retry && !allocSlot.write(draft)) { setError("تعذر حفظ محاولة التخصيص."); return; }
    setPendingAllocation(draft);
    setBusy(true);
    setError(null);
    try {
      await client.allocateMyAccountingEntry(session, {
        commandId: draft.commandId,
        currency,
        invoiceEntryId: invId,
        paymentEntryId: payId,
        amountMinor: amt,
      });
      allocSlot.remove(draft.commandId);
      setPendingAllocation(allocSlot.read());
      setAllocInvoiceId("");
      setAllocPaymentId("");
      setAllocAmount("");
      setMessage("تم تخصيص الدفعة دون إنشاء حركة نقد ثانية.");
      await load();
    } catch (err) {
      if (isDefiniteWriteRejection(err)) {
        allocSlot.remove(draft.commandId);
        setPendingAllocation(allocSlot.read());
      }
      if (err instanceof ServiceError && err.status === 409) {
        setError("تجاوز المبلغ المتاح أو أحد القيدين معكوس.");
      } else {
        setError("لم تتأكد نتيجة التخصيص. أعد محاولة الطلب المحفوظ.");
      }
    } finally {
      setBusy(false);
    }
  };

  const releaseAllocation = async (id: number) => {
    setBusy(true);
    setError(null);
    try {
      await client.releaseMyAccountingAllocation(session, id, {
        commandId: merchantRequestId(),
        currency,
        reason: "إعادة تخصيص في دفتري",
      });
      setMessage("تم فك التخصيص وإتاحة المبلغ لإعادة التخصيص.");
      await load();
    } catch {
      setError("تعذر فك التخصيص.");
    } finally {
      setBusy(false);
    }
  };

  const sharePreviewText = (e: AccountingEntry) =>
    `سند بثواني — ${ENTRY_LABELS[e.entryKind]} #${e.id}\nالتاريخ: ${e.entryDate}\nالمبلغ: ${formatMoney(e.amountMinor, e.currency)}${e.description ? `\nالوصف: ${e.description}` : ""}`;

  const copyPreview = async (e: AccountingEntry) => {
    try {
      if (typeof navigator !== "undefined" && navigator.clipboard) {
        await navigator.clipboard.writeText(sharePreviewText(e));
        setMessage("تم نسخ نص المستند المحدد فقط.");
      }
    } catch {
      setError("تعذر نسخ النص تلقائيًا.");
    }
  };

  const totals = summary?.totalsByCurrency[0];
  const activeAllocations = allocations.filter((a) => !a.releasedAt);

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
      {pendingDraft === "unavailable" ? <Banner tone="danger">تعذر استعادة أمر الدفتر المعلق. لا ترسل أمرًا جديدًا قبل التحقق.</Banner> : pendingDraft ? (
        <Banner tone="warning">
          توجد مسودة معلّقة محفوظة لحسابك ({ENTRY_LABELS[pendingDraft.entryKind]} — {pendingDraft.amountMinor} {currency}).
          {" "}
          <Button variant="secondary" disabled={busy} onPress={() => void submitEntry(pendingDraft)}>
            إعادة إرسال نفس الأمر
          </Button>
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
            {(["sale_invoice", "supplier_bill", "receipt", "expense", "payment", "advance", "transfer"] as const).map((k) => (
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
          <Body color="muted">الطرف المرتبط بالقيد لتخصيص الدفعات لاحقًا</Body>
          <Row gap="sm" flexWrap="wrap">
            <Button variant={partyId === undefined ? "tonal" : "secondary"} onPress={() => setPartyId(undefined)}>دون طرف</Button>
            {summary?.parties.filter(p => p.kind === "customer" || p.kind === "supplier").map(p =>
              <Button key={p.id} variant={partyId === p.id ? "tonal" : "secondary"} onPress={() => setPartyId(p.id)}>{p.name}</Button>
            )}
          </Row>
          <Row gap="sm" flexWrap="wrap">
            <Button variant={partyKind === "customer" ? "tonal" : "secondary"} onPress={() => setPartyKind("customer")}>عميل</Button>
            <Button variant={partyKind === "supplier" ? "tonal" : "secondary"} onPress={() => setPartyKind("supplier")}>مورد</Button>
          </Row>
          <Field label="اسم طرف جديد" value={partyName} onChangeText={setPartyName} maxLength={120} />
          {pendingParty && pendingParty !== "unavailable" ?
            <Button disabled={busy} onPress={() => void submitParty(pendingParty)}>إعادة محاولة إضافة {pendingParty.name}</Button> :
            <Button variant="secondary" disabled={busy || !!pendingParty || !partyName.trim()} onPress={() => void submitParty()}>إضافة الطرف</Button>}
          {pendingParty === "unavailable" ? <Body role="alert">تعذر قراءة محاولة إضافة الطرف المحفوظة.</Body> : null}
          <Field label={`المبلغ (${currency})`} value={amountMinor} onChangeText={setAmountMinor} />
          <Field label="التاريخ (YYYY-MM-DD)" value={entryDate} onChangeText={setEntryDate} />
          <Field label="الوصف" value={description} onChangeText={setDescription} />
          <Button disabled={busy || !!pendingDraft} onPress={() => void submitEntry()}>
            {busy ? "جارٍ الترحيل..." : "حفظ القيد"}
          </Button>
        </Stack>
      </Card>

      <Card>
        <Stack gap="sm">
          <Title>تخصيص دفعة على فاتورة (دون حركة نقد ثانية)</Title>
          <Row gap="sm" flexWrap="wrap">
            <Field label="رقم الفاتورة" value={allocInvoiceId} onChangeText={setAllocInvoiceId} />
            <Field label="رقم الدفعة / السلفة" value={allocPaymentId} onChangeText={setAllocPaymentId} />
            <Field label={`المبلغ (${currency})`} value={allocAmount} onChangeText={setAllocAmount} />
          </Row>
          {pendingAllocation && pendingAllocation !== "unavailable" ?
            <Button disabled={busy} onPress={() => void submitAllocation(pendingAllocation)}>إعادة محاولة التخصيص المحفوظ</Button> :
            <Button variant="secondary" disabled={busy || !!pendingAllocation} onPress={() => void submitAllocation()}>تخصيص</Button>}
          {pendingAllocation === "unavailable" ? <Body role="alert">تعذر قراءة محاولة التخصيص المحفوظة.</Body> : null}
          {activeAllocations.length > 0 ? (
            <Stack gap="xs">
              {activeAllocations.map((a) => (
                <Row key={a.id} justifyContent="space-between" alignItems="center">
                  <Body>
                    فاتورة #{a.invoiceEntryId} ← دفعة #{a.paymentEntryId} ({formatMoney(a.amountMinor, a.currency)})
                  </Body>
                  <Button variant="secondary" disabled={busy} onPress={() => void releaseAllocation(a.id)}>
                    فك التخصيص
                  </Button>
                </Row>
              ))}
            </Stack>
          ) : null}
        </Stack>
      </Card>

      {previewEntry ? (
        <Card testID="merchant-share-preview">
          <Stack gap="xs">
            <Row justifyContent="space-between" alignItems="center">
              <Title>معاينة مشاركة المستند #{previewEntry.id}</Title>
              <Button variant="secondary" onPress={() => setPreviewEntry(null)}>
                إغلاق
              </Button>
            </Row>
            <Body>
              {ENTRY_LABELS[previewEntry.entryKind]} — {formatMoney(previewEntry.amountMinor, previewEntry.currency)} •{" "}
              {previewEntry.entryDate} {previewEntry.description ? `• ${previewEntry.description}` : ""}
            </Body>
            <Body color="muted">لا تتضمن هذه المعاينة أي قيود أخرى أو معلومات من دفتر آخر.</Body>
            <Button variant="secondary" onPress={() => void copyPreview(previewEntry)}>
              نسخ نص المستند
            </Button>
          </Stack>
        </Card>
      ) : null}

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
                      #{e.id} {ENTRY_LABELS[e.entryKind]} — {formatMoney(e.amountMinor, e.currency)}
                    </Title>
                    <Body color="muted">
                      {e.entryDate} {e.description ? `• ${e.description}` : ""}
                      {e.allocatedMinor > 0 ? ` • مخصص: ${formatMoney(e.allocatedMinor, e.currency)}` : ""}
                      {e.receiptLinkCount > 0 ? ` • استلامات مرتبطة: ${e.receiptLinkCount}` : ""}
                    </Body>
                  </Stack>
                  <Row gap="sm" alignItems="center" flexWrap="wrap">
                    <Button variant="secondary" onPress={() => setPreviewEntry(e)}>
                      معاينة مشاركة
                    </Button>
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
