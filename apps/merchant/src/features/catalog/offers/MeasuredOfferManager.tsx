import {OfferComplementEditor} from './OfferComplementEditor';
import {OfferHoursPanel} from './OfferHoursPanel';
import {OfferPurchaseLimitPanel} from './OfferPurchaseLimitPanel';
import type { ReorderNavigation } from '../catalog-list';
import {OfferAllergenEditor} from './OfferAllergenEditor';
import {OfferPreparationNotePanel} from './OfferPreparationNotePanel';
import {
  formatMoney,
  measurementBase,
  measurementInput,
  parseIntegerInput,
  validBaseAmount,
  type MeasureUnit,
  type MeasurementKind,
  type OwnerVariableOffer,
  ServiceError,
  type CatalogueVariant,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Stack,
} from "@bthwani/ui/components";
import { useEffect, useMemo, useRef, useState } from "react";
import { merchantMeasuredOfferSlot } from "../commands/catalogue-command-storage";
import type { MeasuredOfferCommand } from "./measured-offer-slot";
import { MeasuredOfferForm } from "./MeasuredOfferForm";
import { MeasuredOfferPendingBanner } from "./MeasuredOfferPendingBanner";
import { merchantRequestId, supportsMerchantRequestId } from "../../../commands/request-id";
import type { GTINAccess } from "../identity/GTINLookup";

import {
  MeasuredStockManager,
  readMeasuredStockPending,
} from "../../inventory/measured/MeasuredStockManager";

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
  reorderRequest,
  onReorderHandled,
}: {
  access: GTINAccess;
  blocked: boolean;
  onChanged: () => Promise<void>;
  onPendingChange: (pending: boolean) => void;
  reorderRequest:ReorderNavigation|null;
  onReorderHandled:()=>void;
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
  const [requestedRow,setRequestedRow]=useState<OwnerVariableOffer>();
  const [focus,setFocus]=useState<ReorderNavigation>();
  const [requestFailed,setRequestFailed]=useState(false);
  const [open, setOpen] = useState(() => !!pending || stockPending !== null);
  const [rows, setRows] = useState<OwnerVariableOffer[]>();
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [retry, setRetry] = useState(0);
  const [query, setQuery] = useState("");
  const [matches, setMatches] = useState<CatalogueVariant[]>();
  const [variant, setVariant] = useState<CatalogueVariant>();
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
  // biome-ignore lint/correctness/useExhaustiveDependencies: Retry explicitly reloads the requested offer.
  useEffect(()=>{
    if(!reorderRequest||blocked||!access.active||pending||stockPending!==null)return;
    let live=true;
    setRequestFailed(false);
    void access.client.ownerVariableOffers(access.session,access.storeId,reorderRequest.itemId-1).then(rows=>{
      if(!live)return;
      const row=rows.find(r=>r.itemId===reorderRequest.itemId);
      if(!row){setRequestFailed(true);return}
      setRequestedRow(row);setFocus(reorderRequest);setStockItem(row.itemId);setOpen(true);onReorderHandled();
    },()=>{if(live)setRequestFailed(true)});
    return ()=>{live=false};
  },[reorderRequest,blocked,access.client,access.session,access.storeId,access.active,pending,stockPending,retry,onReorderHandled]);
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
  const displayedRows=[...(rows??[])];
  for(const row of [recoveryRow,requestedRow]){
    if(row&&!displayedRows.some(r=>r.itemId===row.itemId))displayedRows.push(row);
  }
  const rateMinor = parseIntegerInput(rate, 1, Number.MAX_SAFE_INTEGER);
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
        await access.client.storeCatalogue(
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
      {reorderRequest&&requestFailed?<Stack gap="xs">
        <Banner tone="warning" role="alert">تعذّر فتح عرض القياس المطلوب.</Banner>
        <Button variant="secondary" onPress={()=>setRetry(n=>n+1)}>إعادة فتح مخزون القياس</Button>
        <Button variant="ghost" onPress={onReorderHandled}>إلغاء الفتح</Button>
      </Stack>:null}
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
          <MeasuredOfferPendingBanner
            pending={pending}
            kindLabel={kindLabel}
            standardUnit={standardUnit}
            disabled={blocked || busy}
            onConfirm={() => void submit()}
          />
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
              <OfferAllergenEditor access={access} item={row.itemId} displayTitle={row.title} blocked={disabled}/>
              <OfferPreparationNotePanel access={access} item={row.itemId} blocked={disabled}/>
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
                  onPress={() => {setFocus(undefined);setStockItem(row.itemId)}}
                >
                  مخزون القياس — {row.title}
                </Button>
              ) : (
                <MeasuredStockManager
                  access={access}
                  offer={row}
                  focusStock={focus?.itemId===row.itemId?focus.stockId:undefined}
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
          {editing&&!pending?<OfferHoursPanel key={editing.itemId} access={access} itemId={editing.itemId} blocked={disabled}/>:null}
          {editing&&!pending?<OfferComplementEditor key={editing.itemId} access={access} itemId={editing.itemId} blocked={disabled}/>:null}
          {editing&&!pending?<OfferPurchaseLimitPanel key={editing.itemId} access={access} itemId={editing.itemId} blocked={disabled}/>:null}
          {(creating || editing) && !pending ? (
            <MeasuredOfferForm
              creating={creating}
              editing={editing}
              query={query}
              setQuery={setQuery}
              matches={matches}
              variant={variant}
              setVariant={setVariant}
              kind={kind}
              setKind={setKind}
              unit={unit}
              availableBase={availableBase}
              changeUnit={changeUnit}
              stock={stock}
              setStock={setStock}
              rate={rate}
              setRate={setRate}
              currency={currency}
              setCurrency={setCurrency}
              available={available}
              toggleAvailable={() => setAvailable((v) => !v)}
              disabled={disabled}
              valid={valid}
              onSearch={() => void search()}
              onSubmit={() => void submit()}
              onClose={() => {
                setCreating(false);
                setEditing(undefined);
              }}
            />
          ) : null}
        </>
      ) : null}
    </Stack>
  );
}
