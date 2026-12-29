import {PrivateProductContentEditor} from './PrivateProductContentEditor';
import { CatalogueProposals } from "./CatalogueProposals";
import { PrivateVariantImageEditor } from "./PrivateVariantImageEditor";
import { FixedPackForm, type PackMeasurement } from "../offers/FixedPackForm";
import {
  normalizeGTIN,
  ServiceError,
  validCatalogueOffer,
  parseIntegerInput,
  type CatalogueOfferInput,
  type CatalogueVariant,
} from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Field,
  Row,
  Stack,
} from "@bthwani/ui/components";
import { useCallback, useMemo, useRef, useState } from "react";
import { merchantCatalogueSlot } from "../commands/catalogue-command-storage";
import { merchantRequestId, supportsMerchantRequestId } from "../../../commands/request-id";
import type { GTINAccess } from "./GTINLookup";

export function CataloguePicker({
  access,
  blocked,
  onChanged,
  onImagePendingChange,
}: {
  access: GTINAccess;
  blocked: boolean;
  onChanged: () => Promise<void>;
  onImagePendingChange: (pending: boolean) => void;
}) {
  const [imagePending, setImagePending] = useState(false);
  const imagePendingChange = useCallback(
    (value: boolean) => {
      setImagePending(value);
      onImagePendingChange(value);
    },
    [onImagePendingChange],
  );
  const scope = access.client.context(access.session);
  const slot = useMemo(
    () => merchantCatalogueSlot("offer", scope, access.storeId),
    [scope, access.storeId],
  );
  const [pending, setPending] = useState<
    CatalogueOfferInput | null | "unavailable"
  >(() => slot?.read() ?? (slot ? null : "unavailable"));
  const [query, setQuery] = useState("");
  const [rows, setRows] = useState<CatalogueVariant[]>([]);
  const [term, setTerm] = useState("");
  const [selected, setSelected] = useState<CatalogueVariant | null>(null);
  const [packOpen, setPackOpen] = useState(false);
  const [measurement, setMeasurement] = useState<PackMeasurement | undefined>();
  const [unit, setUnit] = useState("قطعة");
  const [price, setPrice] = useState("");
  const [currency, setCurrency] = useState("YER");
  const [qty, setQty] = useState("1");
  const [available, setAvailable] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const lock = useRef(false);
  function resetPack() {
    if (measurement) {
      setMeasurement(undefined);
      setUnit("قطعة");
      setPrice("");
      setQty("1");
    }
    setPackOpen(false);
  }
  async function search(after = 0) {
    if (lock.current || !access.active) return;
    lock.current = true;
    setBusy(true);
    setError("");
    try {
      const q = after ? term : (normalizeGTIN(query) ?? query.trim());
      const data = await access.client.storeCatalogue(
        access.session,
        access.storeId,
        q,
        after,
      );
      setRows((old) => (after ? [...old, ...data] : data));
      setTerm(q);
      setSelected(null);
      resetPack();
    } catch {
      setError("تعذر تحميل الكتالوج.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  async function submit() {
    if (
      lock.current ||
      blocked ||
      !access.active ||
      !slot ||
      pending === "unavailable"
    )
      return;
    const p = parseIntegerInput(price, 1, Number.MAX_SAFE_INTEGER),
      n = parseIntegerInput(qty, 0, 2147483647);
    let input = pending;
    if (!input) {
      if (!selected || p === null || n === null || !supportsMerchantRequestId())
        return;
      input = {
        requestId: merchantRequestId(),
        variantId: selected.variantId,
        unit: unit.trim(),
        priceMinor: p,
        currency: currency.trim(),
        stockQty: n,
        available,
        ...(measurement ? { measurement } : {}),
      };
      if (!validCatalogueOffer(input)) return;
      if (!slot.write(input)) {
        setError("تعذر حفظ مرجع العملية للاستعادة.");
        return;
      }
      setPending(input);
    }
    lock.current = true;
    setBusy(true);
    setError("");
    try {
      await access.client.createStoreCatalogueOffer(
        access.session,
        access.storeId,
        input,
      );
      slot.remove(input.requestId);
      setPending(null);
      setSelected(null);
      setPrice("");
      setQty("1");
      setUnit("قطعة");
      setMeasurement(undefined);
      setPackOpen(false);
      setAvailable(true);
      try {
        await onChanged();
      } catch {
        setError("تم الحفظ. تعذر تحديث قائمة الأصناف، حدّثها لاحقًا.");
      }
    } catch (e) {
      if (e instanceof ServiceError && [400, 404, 409].includes(e.status)) {
        slot.remove(input.requestId);
        setPending(null);
        setError(
          e.status === 409
            ? "هذا المتغير مرتبط بالمتجر بالفعل أو توجد بيانات متعارضة."
            : "تعذر قبول بيانات العرض.",
        );
      } else
        setError("لم تتأكد النتيجة. أعد تأكيد العملية نفسها لاستعادة نتيجتها.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  const p = parseIntegerInput(price, 0, Number.MAX_SAFE_INTEGER),
    n = parseIntegerInput(qty, 0, 2147483647);
  const canSave =
    (!!pending && pending !== "unavailable") ||
    (!!selected &&
      p !== null &&
      n !== null &&
      !!unit.trim() &&
      /^[A-Z]{3}$/.test(currency.trim()));
  return (
    <Stack gap="sm">
      <Body>ابحث عن منتج متاح للمتاجر أو خاص بمتجرك، ثم حدّد سعر العرض وسجّل المخزون.</Body>
      {error ? <Banner tone="warning">{error}</Banner> : null}
      {pending === "unavailable" ? (
        <Banner tone="warning">
          تعذر قراءة مرجع العملية السابقة. لا تبدأ عملية جديدة حتى تستعيد سياق
          الحساب.
        </Banner>
      ) : null}
      {pending && pending !== "unavailable" ? (
        <Button disabled={busy || blocked} onPress={() => void submit()}>
          إعادة تأكيد إضافة المتغير #{pending.variantId}
        </Button>
      ) : null}
      {!pending ? (
        <>
          <Field
            label="اسم المنتج أو الباركود"
            value={query}
            onChangeText={setQuery}
            disabled={busy || blocked || imagePending}
          />
          <Button
            variant="secondary"
            disabled={busy || blocked || imagePending}
            onPress={() => void search()}
          >
            بحث في الكتالوج
          </Button>
          {rows.map((row) => (
            <Button
              key={row.variantId}
              variant={
                selected?.variantId === row.variantId ? "tonal" : "ghost"
              }
              disabled={busy || blocked || imagePending}
              onPress={() => {
                if (selected?.variantId !== row.variantId) resetPack();
                setSelected(row);
                setError("");
              }}
            >
              {row.scopeStoreId === null ? "متاح للمتاجر" : "خاص بمتجرك"} · {row.title}{" "}
              · {row.brand} · {row.label}
              {row.gtin ? ` · ${row.gtin}` : ""}
            </Button>
          ))}
          {rows.length > 0 && rows.length % 50 === 0 ? (
            <Button
              variant="secondary"
              disabled={busy || blocked || imagePending}
              onPress={() => {
                const last = rows.at(-1);
                if (last) void search(last.variantId);
              }}
            >
              تحميل المزيد
            </Button>
          ) : null}
          {selected ? (
            <Stack gap="sm">
              <Badge tone="accent">
                {selected.scopeStoreId === null ? "متاح للمتاجر" : "خاص بمتجرك"}
              </Badge>
              <Body>
                {selected.title} · {selected.label}
              </Body>
              {selected.scopeStoreId === access.storeId ? (
                <>
                <PrivateProductContentEditor key={selected.productId} access={access} row={selected}
                  blocked={busy||blocked||!!pending} onSaved={(revision,content)=>{
                   setSelected(old=>old?{...old,revision,content}:old);
                   setRows(old=>old.map(row=>row.productId===selected.productId?{...row,revision,content}:row));
                  }}/>
                <PrivateVariantImageEditor
                  key={selected.variantId}
                  access={access}
                  variantId={selected.variantId}
                  blocked={busy || blocked || !!pending}
                  onPendingChange={imagePendingChange}
                />
                </>
              ) : (
                <Body color="muted">يدير المشغّل صور المنتجات المتاحة للمتاجر.</Body>
              )}
              <Button
                variant="secondary"
                disabled={busy || blocked || !!pending}
                onPress={() => setPackOpen((v) => !v)}
              >
                حساب عبوات ثابتة القياس
              </Button>
              {packOpen ? (
                <FixedPackForm
                  busy={busy || blocked}
                  currency={currency.trim()}
                  onClose={() => setPackOpen(false)}
                  onApply={(pack, definition) => {
                    setUnit(pack.unit);
                    setPrice(String(pack.priceMinor));
                    setQty(String(pack.stockQty));
                    setMeasurement(definition);
                    setPackOpen(false);
                  }}
                />
              ) : null}
              {measurement ? (
                <Stack gap="xs">
                  <Body>تم اعتماد القياس والسعر والمخزون من حساب العبوات.</Body>
                  <Button
                    variant="secondary"
                    disabled={busy || blocked}
                    onPress={resetPack}
                  >
                    إلغاء تعريف العبوة
                  </Button>
                </Stack>
              ) : null}
              <Field
                label="وحدة البيع"
                value={unit}
                onChangeText={setUnit}
                disabled={busy || blocked || !!measurement}
              />
              <Field
                label="السعر بالوحدة الصغرى للعملة"
                keyboardType="numeric"
                value={price}
                onChangeText={setPrice}
                disabled={busy || blocked || !!measurement}
              />
              <Field
                label="العملة"
                value={currency}
                onChangeText={setCurrency}
                disabled={busy || blocked || !!measurement}
              />
              <Field
                label="المخزون الأولي"
                keyboardType="numeric"
                value={qty}
                onChangeText={setQty}
                disabled={busy || blocked || !!measurement}
              />
              <Row gap="sm">
                <Button
                  variant="secondary"
                  selected={available}
                  disabled={busy || blocked}
                  onPress={() => setAvailable((v) => !v)}
                >
                  {available ? "متاح للبيع" : "غير متاح للبيع"}
                </Button>
              </Row>
              <Button
                disabled={busy || blocked || imagePending || !canSave}
                onPress={() => void submit()}
              >
                إضافة إلى المتجر
              </Button>
            </Stack>
          ) : null}
        </>
      ) : null}
      <CatalogueProposals
        access={access}
        selected={selected}
        blocked={blocked || busy || imagePending}
        onSelect={(v) => {
          if (selected?.variantId !== v.variantId) resetPack();
          setSelected(v);
          setError("");
        }}
      />
    </Stack>
  );
}
