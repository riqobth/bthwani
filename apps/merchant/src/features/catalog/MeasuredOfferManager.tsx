import {
  formatMoney,
  measurementBase,
  measurementInput,
  measurementUnit,
  parseIntegerInput,
  validBaseAmount,
  type MeasureUnit,
  type MeasurementKind,
  type OwnerVariableOffer,
  ServiceError,
  type SharedCatalogueVariant,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Field,
  Row,
  Stack,
} from "@bthwani/ui-expo/components";
import { useEffect, useMemo, useRef, useState } from "react";
import { merchantMeasuredOfferSlot } from "./catalogue-command-storage";
import type { MeasuredOfferCommand } from "./measured-offer-slot";
import { merchantRequestId, supportsMerchantRequestId } from "../request-id";
import type { GTINAccess } from "./GTINLookup";

import {
  MeasuredStockManager,
  readMeasuredStockPending,
} from "../inventory/MeasuredStockManager";

const kindLabel: Record<MeasurementKind, string> = {
  mass: "وزن",
  volume: "حجم",
  length: "طول",
};
const standardUnit: Record<MeasurementKind, string> = {
  mass: "كغ",
  volume: "لتر",
  length: "متر",
};

export function MeasuredOfferManager({
  access,
  blocked,
  onChanged,
  onPendingChange,
}: {
  access: GTINAccess;
  blocked: boolean;
  onChanged: () => Promise<void>;
  onPendingChange: (pending: boolean) => void;
}) {
  const scope = access.client.context(access.session);
  const slot = useMemo(
    () => merchantMeasuredOfferSlot(scope, access.storeId),
    [scope, access.storeId],
  );
  const [pending, setPending] = useState<
    MeasuredOfferCommand | null | "unavailable"
  >(() => slot?.read() ?? (slot ? null : "unavailable"));
  const [stockPending, setStockPending] = useState<
    number | "unavailable" | null
  >(() => readMeasuredStockPending(access));
  const [stockItem, setStockItem] = useState<number | null>(() =>
    typeof stockPending === "number" ? stockPending : null,
  );
  const [recoveryRow, setRecoveryRow] = useState<OwnerVariableOffer>();
  const [open, setOpen] = useState(() => !!pending || stockPending !== null);
  const [rows, setRows] = useState<OwnerVariableOffer[]>();
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [retry, setRetry] = useState(0);
  const [query, setQuery] = useState("");
  const [matches, setMatches] = useState<SharedCatalogueVariant[]>();
  const [variant, setVariant] = useState<SharedCatalogueVariant>();
  const [editing, setEditing] = useState<OwnerVariableOffer>();
  const [creating, setCreating] = useState(false);
  const [kind, setKind] = useState<MeasurementKind>("mass");
  const [unit, setUnit] = useState<MeasureUnit>("standard");
  const [stock, setStock] = useState("1");
  const [rate, setRate] = useState("");
  const [currency, setCurrency] = useState("YER");
  const [available, setAvailable] = useState(true);
  const writing = useRef(false);
  const generation = useRef(0);
  useEffect(() => {
    onPendingChange(!!pending || stockPending !== null);
    return () => onPendingChange(false);
  }, [pending, stockPending, onPendingChange]);
  // biome-ignore lint/correctness/useExhaustiveDependencies: retry explicitly reloads the saved stock offer.
  useEffect(() => {
    if (typeof stockPending !== "number") {
      setRecoveryRow(undefined);
      return;
    }
    let active = true;
    void access.client
      .ownerVariableOffers(access.session, access.storeId, stockPending - 1)
      .then(
        (data) => {
          if (active) {
            const row = data.find((entry) => entry.itemId === stockPending);
            setRecoveryRow(row);
            if (!row)
              setMessage(
                "تعذر العثور على عرض حركة المخزون المحفوظة. استعد وصول المتجر قبل المتابعة.",
              );
          }
        },
        () => {
          if (active)
            setMessage("تعذر تحميل عرض حركة المخزون المحفوظة. أعد المحاولة.");
        },
      );
    return () => {
      active = false;
    };
  }, [access.client, access.session, access.storeId, stockPending, retry]);
  // biome-ignore lint/correctness/useExhaustiveDependencies: retry explicitly reloads the offer list.
  useEffect(() => {
    if (!access.active || !open) return;
    const n = ++generation.current;
    setRows(undefined);
    setFailed(false);
    void access.client
      .ownerVariableOffers(access.session, access.storeId, 0)
      .then(
        (data) => {
          if (n === generation.current) setRows(data);
        },
        () => {
          if (n === generation.current) setFailed(true);
        },
      );
    return () => {
      generation.current++;
    };
  }, [
    access.client,
    access.session,
    access.storeId,
    access.active,
    retry,
    open,
  ]);
  const disabled =
    blocked || busy || !access.active || !!pending || stockPending !== null;
  const displayedRows =
    recoveryRow && !rows?.some((row) => row.itemId === recoveryRow.itemId)
      ? [...(rows ?? []), recoveryRow]
      : rows;
  const rateMinor = parseIntegerInput(rate, 0, Number.MAX_SAFE_INTEGER);
  const availableBase = measurementBase(stock, unit);
  const valid =
    rateMinor !== null &&
    /^[A-Z]{3}$/.test(currency) &&
    (editing !== undefined ||
      (!!variant &&
        availableBase !== null &&
        validBaseAmount(availableBase, true)));
  function create() {
    setCreating(true);
    setEditing(undefined);
    setVariant(undefined);
    setMatches(undefined);
    setKind("mass");
    setUnit("standard");
    setStock("1");
    setRate("");
    setCurrency("YER");
    setAvailable(true);
    setMessage("");
  }
  function edit(row: OwnerVariableOffer) {
    setCreating(false);
    setVariant(undefined);
    setEditing(row);
    setKind(row.kind);
    setRate(String(row.rateMinor));
    setCurrency(row.currency);
    setAvailable(row.available);
    setMessage("");
  }
  async function search() {
    if (disabled || writing.current) return;
    writing.current = true;
    setBusy(true);
    setMessage("");
    try {
      setMatches(
        await access.client.storeSharedCatalogue(
          access.session,
          access.storeId,
          query.trim(),
          0,
        ),
      );
    } catch {
      setMessage("تعذر البحث في الكتالوج. أعد المحاولة.");
    } finally {
      writing.current = false;
      setBusy(false);
    }
  }
  async function more() {
    const last = rows?.at(-1);
    if (disabled || writing.current || !last) return;
    writing.current = true;
    setBusy(true);
    setMessage("");
    try {
      const next = await access.client.ownerVariableOffers(
        access.session,
        access.storeId,
        last.itemId,
      );
      setRows((old) => [...(old ?? []), ...next]);
    } catch {
      setMessage("تعذر تحميل العروض التالية. أعد المحاولة.");
    } finally {
      writing.current = false;
      setBusy(false);
    }
  }
  async function submit() {
    if (
      blocked ||
      writing.current ||
      !access.active ||
      !slot ||
      pending === "unavailable" ||
      stockPending !== null
    )
      return;
    let command = pending;
    if (!command) {
      if (!valid || rateMinor === null || !supportsMerchantRequestId()) return;
      const requestId = merchantRequestId();
      if (editing)
        command = {
          action: "update",
          itemId: editing.itemId,
          input: {
            requestId,
            revision: editing.revision,
            kind,
            rateMinor,
            currency,
            available,
          },
        };
      else if (variant && availableBase !== null)
        command = {
          action: "create",
          input: {
            requestId,
            variantId: variant.variantId,
            kind,
            rateMinor,
            currency,
            availableBase,
            available,
          },
        };
      if (!command || !slot.write(command)) {
        setMessage("تعذر حفظ مرجع العملية للاستعادة.");
        return;
      }
      setPending(command);
    }
    writing.current = true;
    setBusy(true);
    setMessage("");
    try {
      if (command.action === "create")
        await access.client.createVariableOffer(
          access.session,
          access.storeId,
          command.input,
        );
      else
        await access.client.updateVariableOffer(
          access.session,
          access.storeId,
          command.itemId,
          command.input,
        );
      slot.remove(command.input.requestId);
      setPending(null);
      setCreating(false);
      setEditing(undefined);
      setVariant(undefined);
      setMessage("تم حفظ عرض القياس.");
      setRetry((n) => n + 1);
      try {
        await onChanged();
      } catch {
        setMessage("تم الحفظ. تعذر تحديث الكتالوج، حدّثه لاحقًا.");
      }
    } catch (error) {
      if (
        error instanceof ServiceError &&
        [400, 404, 409].includes(error.status)
      ) {
        slot.remove(command.input.requestId);
        setPending(null);
        setMessage("لم يُقبل التغيير. راجع أحدث بيانات العرض قبل المحاولة.");
        setRetry((n) => n + 1);
        setEditing(undefined);
        setCreating(false);
      } else setMessage("لم تتأكد النتيجة. أعد تأكيد العملية نفسها.");
    } finally {
      writing.current = false;
      setBusy(false);
    }
  }
  function changeUnit(next: MeasureUnit) {
    if (next === unit || availableBase === null) return;
    setStock(measurementInput(availableBase, next));
    setUnit(next);
  }
  return (
    <Stack gap="sm" testID="merchant-measured-offers">
      <Button
        variant="secondary"
        expanded={open || !!pending || stockPending !== null}
        disabled={!!pending || busy || stockPending !== null}
        onPress={() => setOpen((v) => !v)}
      >
        عروض القياس المتغير
      </Button>
      {open || pending || stockPending !== null ? (
        <>
          <Body color="muted">
            حدد سعر كل وحدة معيارية ورصيدها الفعلي. يختار العميل المقدار عند
            الطلب.
          </Body>
          {message ? (
            <Banner tone="info" role="status">
              {message}
            </Banner>
          ) : null}
          {pending === "unavailable" ? (
            <Banner tone="warning">
              تعذر قراءة مرجع العملية السابقة. استعد سياق الحساب قبل إجراء
              تغيير.
            </Banner>
          ) : pending ? (
            <Stack gap="xs">
              <Body emphasis="strong">مراجعة عملية القياس المحفوظة</Body>
              <Body>
                {pending.action === "create"
                  ? "إنشاء عرض للمنتج رقم " + pending.input.variantId
                  : "تعديل العرض رقم " +
                    pending.itemId +
                    " · الإصدار " +
                    pending.input.revision}
              </Body>
              <Body>
                {kindLabel[pending.input.kind]} ·{" "}
                {formatMoney(pending.input.rateMinor, pending.input.currency)}{" "}
                لكل 1 {standardUnit[pending.input.kind]}
              </Body>
              {pending.action === "create" ? (
                <Body>
                  الرصيد الأولي {pending.input.availableBase}{" "}
                  {measurementUnit(pending.input.kind)}
                </Body>
              ) : null}
              <Body>{pending.input.available ? "متاح للبيع" : "متوقف"}</Body>
              <Button disabled={blocked || busy} onPress={() => void submit()}>
                إعادة تأكيد عملية القياس نفسها
              </Button>
            </Stack>
          ) : null}
          {stockPending === "unavailable" ? (
            <Banner tone="warning">
              تعذر قراءة مرجع حركة المخزون. استعد سياق الحساب قبل إجراء تغيير.
            </Banner>
          ) : typeof stockPending === "number" && !recoveryRow ? (
            <Button
              variant="secondary"
              disabled={blocked || busy}
              onPress={() => setRetry((n) => n + 1)}
            >
              إعادة تحميل عرض حركة المخزون
            </Button>
          ) : null}
          {!rows && !failed ? (
            <Body role="status">جارٍ تحميل عروض القياس…</Body>
          ) : null}
          {failed ? (
            <Stack gap="xs">
              <Body role="alert" color="warning">
                تعذر تحميل عروض القياس.
              </Body>
              <Button
                variant="secondary"
                disabled={busy}
                onPress={() => setRetry((n) => n + 1)}
              >
                إعادة تحميل عروض القياس
              </Button>
            </Stack>
          ) : null}
          {rows?.length === 0 ? (
            <Body color="muted">لا توجد عروض قياس متغير.</Body>
          ) : null}
          {displayedRows?.map((row) => (
            <Stack key={row.itemId} gap="xs">
              <Body>
                {row.title} · {formatMoney(row.rateMinor, row.currency)} لكل 1{" "}
                {standardUnit[row.kind]} · {row.centralAvailableBase}{" "}
                {row.baseUnit} مركزي · {row.available ? "متاح" : "متوقف"}
              </Body>
              <Button
                variant="secondary"
                disabled={disabled}
                onPress={() => edit(row)}
              >
                تحرير عرض القياس — {row.title}
              </Button>
              {stockItem !== row.itemId ? (
                <Button
                  variant="secondary"
                  disabled={disabled}
                  onPress={() => setStockItem(row.itemId)}
                >
                  مخزون القياس — {row.title}
                </Button>
              ) : (
                <MeasuredStockManager
                  access={access}
                  offer={row}
                  blocked={
                    blocked ||
                    busy ||
                    !!pending ||
                    (stockPending !== null && stockPending !== row.itemId)
                  }
                  onChanged={onChanged}
                  onPendingChange={(value) =>
                    setStockPending((current) =>
                      value
                        ? row.itemId
                        : current === row.itemId
                          ? null
                          : current,
                    )
                  }
                />
              )}
            </Stack>
          ))}
          {rows && rows.length > 0 && rows.length % 24 === 0 ? (
            <Button
              variant="secondary"
              disabled={disabled}
              onPress={() => void more()}
            >
              تحميل عروض قياس إضافية
            </Button>
          ) : null}
          <Button
            variant="secondary"
            disabled={disabled || !rows}
            onPress={create}
          >
            إضافة عرض بالقياس المتغير
          </Button>
          {(creating || editing) && !pending ? (
            <Stack gap="sm">
              {creating ? (
                <>
                  <Field
                    label="اسم المنتج أو الباركود"
                    value={query}
                    onChangeText={setQuery}
                    disabled={disabled}
                  />
                  <Button
                    variant="secondary"
                    disabled={disabled}
                    onPress={() => void search()}
                  >
                    بحث عن منتج مشترك
                  </Button>
                  {matches?.map((row) => (
                    <Button
                      key={row.variantId}
                      variant={
                        variant?.variantId === row.variantId ? "tonal" : "ghost"
                      }
                      selected={variant?.variantId === row.variantId}
                      disabled={disabled}
                      onPress={() => setVariant(row)}
                    >
                      {row.title} · {row.label}
                    </Button>
                  ))}
                  <Row gap="sm" flexWrap="wrap">
                    {(["mass", "volume", "length"] as const).map((value) => (
                      <Button
                        key={value}
                        selected={kind === value}
                        variant={kind === value ? "primary" : "secondary"}
                        disabled={disabled}
                        onPress={() => setKind(value)}
                      >
                        {kindLabel[value]}
                      </Button>
                    ))}
                  </Row>
                  <Row gap="sm">
                    <Button
                      selected={unit === "base"}
                      disabled={disabled || availableBase === null}
                      onPress={() => changeUnit("base")}
                    >
                      {measurementUnit(kind)}
                    </Button>
                    <Button
                      selected={unit === "standard"}
                      disabled={disabled || availableBase === null}
                      onPress={() => changeUnit("standard")}
                    >
                      {standardUnit[kind]}
                    </Button>
                  </Row>
                  <Field
                    label={
                      "الرصيد الأولي (" +
                      (unit === "base"
                        ? measurementUnit(kind)
                        : standardUnit[kind]) +
                      ")"
                    }
                    value={stock}
                    onChangeText={setStock}
                    keyboardType={unit === "base" ? "numeric" : "decimal-pad"}
                    disabled={disabled}
                  />
                </>
              ) : (
                <Body>
                  {editing?.title} · {kindLabel[kind]}
                </Body>
              )}
              <Field
                label={
                  "السعر لكل 1 " +
                  standardUnit[kind] +
                  " بالوحدة النقدية الصغرى"
                }
                value={rate}
                onChangeText={setRate}
                keyboardType="numeric"
                disabled={disabled}
              />
              <Field
                label="العملة"
                value={currency}
                onChangeText={setCurrency}
                disabled={disabled}
              />
              <Button
                variant="secondary"
                selected={available}
                disabled={disabled}
                onPress={() => setAvailable((v) => !v)}
              >
                {available ? "متاح للبيع" : "متوقف"}
              </Button>
              <Button
                variant="primary"
                disabled={disabled || !valid}
                onPress={() => void submit()}
              >
                حفظ عرض القياس
              </Button>
              <Button
                variant="ghost"
                disabled={disabled}
                onPress={() => {
                  setCreating(false);
                  setEditing(undefined);
                }}
              >
                إغلاق التحرير
              </Button>
            </Stack>
          ) : null}
        </>
      ) : null}
    </Stack>
  );
}
