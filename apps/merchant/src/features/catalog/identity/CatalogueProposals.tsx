import {ProductContentFields} from './ProductContentFields';
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Banner,
  Body,
  Button,
  Field,
  Stack,
} from "@bthwani/ui/components";
import {
  emptyProductContent, validProductContent,
  normalizeGTIN,
  ServiceError,
  productCategoryTree,
  type PublicProductCategory,
  type CatalogueProposal,
  type CatalogueProposalInput,
  type CataloguePromotionInput,
  type CatalogueVariant,
} from "@bthwani/api-client";
import { merchantRequestId, supportsMerchantRequestId } from "../../../commands/request-id";
import { merchantCatalogueSlot } from "../commands/catalogue-command-storage";
import { CatalogueProposalList } from "./CatalogueProposalList";
import { ProductCategoryRequests } from "./ProductCategoryRequests";
import type { GTINAccess } from "./GTINLookup";

export function CatalogueProposals({
  access,
  blocked,
  selected,
  onSelect,
}: {
  access: GTINAccess;
  blocked: boolean;
  selected: CatalogueVariant | null;
  onSelect: (v: CatalogueVariant) => void;
}) {
  const account = access.client.context(access.session);
  const slot = useMemo(
    () => merchantCatalogueSlot("proposal", account, access.storeId),
    [account, access.storeId],
  );
  const promotionSlot = useMemo(
    () => merchantCatalogueSlot("promotion", account, access.storeId),
    [account, access.storeId],
  );
  const [pending, setPending] = useState<
    CatalogueProposalInput | null | "unavailable"
  >(() => slot?.read() ?? (slot ? null : "unavailable"));
  const [promotion, setPromotion] = useState<
    CataloguePromotionInput | null | "unavailable"
  >(() => promotionSlot?.read() ?? (promotionSlot ? null : "unavailable"));
  const [consentProduct, setConsentProduct] = useState<string | null>(null);
  const consent =
    consentProduct !== null && consentProduct === (selected ? `${selected.productId}:${selected.revision}` : null);
  const [open, setOpen] = useState(false);
  const [categories, setCategories] = useState<PublicProductCategory[] | null>(
    null,
  );
  const [categoryId, setCategoryId] = useState<number | null>(null);
  const [categoryQuery, setCategoryQuery] = useState("");
  const [categoryError, setCategoryError] = useState(false);
  const [categoryLoading, setCategoryLoading] = useState(false);
  const [scope, setScope] = useState<"shared" | "store">("store");
  const [title, setTitle] = useState(""),
    [brand, setBrand] = useState(""),
    [label, setLabel] = useState(""),
    [gtin, setGtin] = useState("");
  const [content,setContent]=useState(emptyProductContent);
  const [contentOpen,setContentOpen]=useState(false);
  const [rows, setRows] = useState<CatalogueProposal[]>([]);
  const [busy, setBusy] = useState(false),
    [message, setMessage] = useState("");
  const lock = useRef(false);
  async function load(after = 0) {
    const data = await access.client.storeCatalogueProposals(
      access.session,
      access.storeId,
      after,
    );
    setRows((old) => (after ? [...old, ...data] : data));
  }
  async function refresh() {
    if (lock.current) return;
    lock.current = true;
    setBusy(true);
    setMessage("");
    try {
      await load();
    } catch {
      setMessage("تعذر تحميل الاقتراحات. أعد المحاولة.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  const loadCategories = useCallback(async () => {
    setCategoryLoading(true);
    setCategoryError(false);
    try {
      setCategories(await access.client.publicProductCategories());
    } catch {
      setCategoryError(true);
    } finally {
      setCategoryLoading(false);
    }
  }, [access.client]);
  useEffect(() => {
    if (open && categories === null && !categoryError && !categoryLoading)
      void loadCategories();
  }, [open, categories, categoryError, categoryLoading, loadCategories]);
  async function submit() {
    if (
      lock.current ||
      blocked ||
      !access.active ||
      !slot ||
      pending === "unavailable"
    )
      return;
    let body = pending;
    if (!body) {
      const code = gtin.trim() ? normalizeGTIN(gtin) : "";
      if (
        !title.trim() ||
        !label.trim() ||
        categoryId === null ||
        code === null ||
        !supportsMerchantRequestId()
      ) {
        setMessage(
          "اختر تصنيفًا وأدخل اسم المنتج والمتغير وباركودًا صحيحًا إن وجد.",
        );
        return;
      }
      const text={nameEn:content.nameEn.trim(),descriptionAr:content.descriptionAr.trim(),descriptionEn:content.descriptionEn.trim()};
      if(!validProductContent(text)){setMessage('تحقق من الأسماء والأوصاف.');return}
      body = {
        content:text,
        requestId: merchantRequestId(),
        scope,
        categoryId,
        title: title.trim(),
        brand: brand.trim(),
        label: label.trim(),
        gtin: code,
        attributes: {},
      };
      if (!slot.write(body)) {
        setMessage("تعذر حفظ مرجع الاقتراح للاستعادة.");
        return;
      }
      setPending(body);
    }
    lock.current = true;
    setBusy(true);
    setMessage("");
    try {
      const row = await access.client.submitCatalogueProposal(
        access.session,
        access.storeId,
        body,
      );
      slot.remove(body.requestId);
      setPending(null);
      setContent(emptyProductContent);
      setContentOpen(false);
      setTitle("");
      setBrand("");
      setLabel("");
      setGtin("");
      setCategoryId(null);
      setCategoryQuery("");
      setRows((old) =>
        [...old.filter((x) => x.id !== row.id), row].sort(
          (a, b) => a.id - b.id,
        ),
      );
      setMessage("أُرسل الاقتراح للمراجعة.");
    } catch (e) {
      if (e instanceof ServiceError && [400, 409].includes(e.status)) {
        slot.remove(body.requestId);
        setPending(null);
        setMessage(
          e.status === 409
            ? "توجد هوية أو اقتراح مطابق. ابحث في الكتالوج وراجع اقتراحاتك."
            : "تحقق من بيانات الاقتراح.",
        );
      } else setMessage("لم تتأكد النتيجة. أعد تأكيد الاقتراح نفسه.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  async function promote() {
    if (
      lock.current ||
      blocked ||
      !access.active ||
      !promotionSlot ||
      promotion === "unavailable"
    )
      return;
    let body = promotion;
    if (!body) {
      if (
        !selected ||
        selected.scopeStoreId !== access.storeId ||
        !consent ||
        !supportsMerchantRequestId()
      )
        return;
      body = {
        requestId: merchantRequestId(),
        variantId: selected.variantId,
        revision:selected.revision,
        consent: true,
      };
      if (!promotionSlot.write(body)) {
        setMessage("تعذر حفظ مرجع طلب النشر.");
        return;
      }
      setPromotion(body);
    }
    lock.current = true;
    setBusy(true);
    setMessage("");
    try {
      await access.client.requestCataloguePromotion(
        access.session,
        access.storeId,
        body,
      );
      promotionSlot.remove(body.requestId);
      setPromotion(null);
      setConsentProduct(null);
      setOpen(true);
      setMessage("أُرسل طلب نشر المنتج للمراجعة.");
      try {
        await load();
      } catch {
        setMessage("أُرسل طلب النشر. تعذر تحديث قائمة الاقتراحات.");
      }
    } catch (e) {
      if (e instanceof ServiceError && [400, 404, 409].includes(e.status)) {
        promotionSlot.remove(body.requestId);
        setPromotion(null);
        setConsentProduct(null);
        setMessage("تعذر طلب النشر. راجع الاقتراحات أو حدّث بيانات المنتج.");
      } else setMessage("لم تتأكد نتيجة طلب النشر. أعد تأكيد الطلب نفسه.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  return (
    <Stack gap="sm">
      {promotion === "unavailable" ? (
        <Banner tone="warning">
          تعذر قراءة مرجع طلب النشر السابق. استعد سياق الحساب قبل المتابعة.
        </Banner>
      ) : null}
      {(promotion && promotion !== "unavailable") ||
      selected?.scopeStoreId === access.storeId ? (
        <Stack gap="xs">
          <Body>
            طلب نشر المنتج الخاص يشمل أسماءه وأوصافه وجميع متغيراته وصوره للمتاجر المؤهلة بعد
            مراجعة المشغّل.
          </Body>
          {selected?.content&&selected.scopeStoreId===access.storeId?<Body>
            {[selected.content.nameEn,selected.content.descriptionAr,selected.content.descriptionEn].filter(Boolean).join(' · ')||'لا توجد أسماء أو أوصاف إضافية.'}
          </Body>:null}
          {!promotion ? (
            <Button
              variant="secondary"
              selected={consent}
              disabled={busy}
              onPress={() =>
                setConsentProduct(
                  consent || !selected ? null : `${selected.productId}:${selected.revision}`,
                )
              }
            >
              {consent
                ? "تم تأكيد حقوق النشر"
                : "أؤكد حصولي على موافقة أصحاب الحقوق للنشر"}
            </Button>
          ) : null}
          <Button
            disabled={
              busy ||
              blocked ||
              !promotionSlot ||
              promotion === "unavailable" ||
              (!promotion && !consent)
            }
            onPress={() => void promote()}
          >
            {promotion ? "إعادة تأكيد طلب النشر" : "طلب إتاحة المنتج للمتاجر"}
          </Button>
        </Stack>
      ) : null}
      {message && !open ? (
        <Banner tone="info" role="status">
          {message}
        </Banner>
      ) : null}
      <Button
        variant="secondary"
        expanded={open}
        onPress={() => {
          setOpen((v) => !v);
          if (!open) void refresh();
        }}
      >
        اقتراح منتج ومتابعة الاقتراحات
      </Button>
      {open ? (
        <Stack gap="sm">
          <Body>
            ابحث أولًا عن المنتج الموجود. يراجع المشغّل الاقتراح قبل إتاحته.
          </Body>
          {message ? (
            <Banner tone="info" role="status">
              {message}
            </Banner>
          ) : null}
          {!slot || pending === "unavailable" ? (
            <Banner tone="warning">
              تعذر استعادة مرجع الاقتراح في سياق الحساب الحالي.
            </Banner>
          ) : null}
          <Button
            variant="secondary"
            selected={scope === "store"}
            disabled={busy || !!pending}
            onPress={() => setScope("store")}
          >
            خاص بمتجري
          </Button>
          <Button
            variant="secondary"
            selected={scope === "shared"}
            disabled={busy || !!pending}
            onPress={() => setScope("shared")}
          >
            متاح للمتاجر
          </Button>
          <Stack gap="xs">
            <Body emphasis="strong">تصنيف المنتج من المنصة</Body>
            {categoryLoading ? (
              <Body role="status">جارٍ تحميل التصنيفات…</Body>
            ) : null}
            {categoryError ? (
              <Banner tone="warning">
                تعذر تحميل التصنيفات.
                <Button
                  variant="secondary"
                  onPress={() => void loadCategories()}
                >
                  إعادة المحاولة
                </Button>
              </Banner>
            ) : null}
            {categories !== null ? (
              <>
                <Field
                  label="ابحث عن تصنيف"
                  value={categoryQuery}
                  onChangeText={setCategoryQuery}
                  disabled={busy || !!pending}
                />
                {productCategoryTree(categories)
                  .filter(({ path }) => path.includes(categoryQuery.trim()))
                  .map(({ category: c, path }) => (
                    <Button
                      key={c.id}
                      variant="secondary"
                      selected={
                        categoryId === c.id ||
                        (pending && pending !== "unavailable"
                          ? pending.categoryId
                          : null) === c.id
                      }
                      disabled={busy || !!pending}
                      onPress={() => setCategoryId(c.id)}
                    >
                      {path}
                    </Button>
                  ))}
                {!categories.length ? (
                  <Body color="muted">لا توجد تصنيفات منشورة حاليًا.</Body>
                ) : null}
              </>
            ) : null}
          </Stack>
          <ProductCategoryRequests access={access} blocked={blocked || busy} />
          <Field
            label="اسم المنتج المقترح"
            value={title}
            onChangeText={setTitle}
            disabled={busy || !!pending}
            maxLength={120}
          />
          <Button variant="secondary" disabled={busy||!!pending} onPress={()=>setContentOpen(v=>!v)}>
            {contentOpen?'إخفاء الأسماء والأوصاف':'إضافة أسماء وأوصاف اختيارية'}
          </Button>
          {contentOpen?<ProductContentFields value={content} onChange={setContent} disabled={busy||!!pending}/>:null}
          <Field
            label="العلامة التجارية المقترحة"
            value={brand}
            onChangeText={setBrand}
            disabled={busy || !!pending}
            maxLength={120}
          />
          <Field
            label="المتغير أو الحجم المقترح"
            value={label}
            onChangeText={setLabel}
            disabled={busy || !!pending}
            maxLength={120}
          />
          <Field
            label="الباركود المقترح"
            value={gtin}
            onChangeText={setGtin}
            disabled={busy || !!pending}
            keyboardType="numeric"
          />
          {pending && pending !== "unavailable" ? (
            <Body>
              الاقتراح المحفوظ {pending.title} · {pending.label} · تصنيف #
              {pending.categoryId}
            </Body>
          ) : null}
          <Button
            disabled={busy || blocked || !slot || pending === "unavailable"}
            onPress={() => void submit()}
          >
            {pending ? "إعادة تأكيد الاقتراح" : "إرسال الاقتراح"}
          </Button>
          <CatalogueProposalList
            rows={rows}
            busy={busy}
            blocked={blocked}
            onRefresh={() => void refresh()}
            onSelect={onSelect}
            onLoadMore={(lastId) => {
              if (lock.current) return;
              lock.current = true;
              setBusy(true);
              void load(lastId)
                .catch(() => setMessage("تعذر تحميل المزيد."))
                .finally(() => {
                  lock.current = false;
                  setBusy(false);
                });
            }}
          />
        </Stack>
      ) : null}
    </Stack>
  );
}
