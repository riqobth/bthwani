import {
  type ClassifiedCategory,
  type ClassifiedCondition,
  type ClassifiedContactMethod,
  type ClassifiedOwnerListing,
  type ClassifiedPublicListing,
  type ClassifiedReportRequest,
  formatMoney,
  parseMoneyInput,
  type ClassifiedListingFilters,
  type ProductClient,
  type PublicCity,
  ServiceError,
  type Session,
} from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  Field,
  ItemTitle,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { uuid } from "expo";
import { router } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";
import { Linking, Pressable } from "react-native";
import {
  clearPendingClassified,
  readPendingClassified,
  savePendingClassified,
  type PendingClassifiedCommand,
} from "./classified-checkpoint";
import { classifiedContactTarget } from "./classified-contact-target";
import { parseClassifiedPriceFilters } from "./classified-price-filter";

const stateLabels: Record<string, string> = {
  draft: "مسودة",
  pending_review: "قيد المراجعة",
  published: "منشور",
  rejected: "مرفوض",
  sold: "مباع",
  withdrawn: "مسحوب",
  suspended: "موقوف",
  expired: "منتهي",
};

const conditionLabels: Record<ClassifiedCondition, string> = {
  new: "جديد",
  used: "مستعمل",
  other: "حالة أخرى",
};

const methodLabels: Record<ClassifiedContactMethod, string> = {
  phone: "اتصال هاتفي",
  sms: "رسالة نصية",
  whatsapp: "واتساب",
};

const reportReasons: {
  value: ClassifiedReportRequest["reason"];
  label: string;
}[] = [
  { value: "prohibited", label: "محتوى ممنوع" },
  { value: "fraud", label: "احتيال مشتبه به" },
  { value: "spam", label: "محتوى مزعج" },
  { value: "wrong_category", label: "تصنيف غير صحيح" },
  { value: "sold", label: "مباع مسبقًا" },
  { value: "other", label: "سبب آخر" },
];

type ListingForm = {
  editingId: number | null;
  expectedRevision: string | null;
  categoryId: string;
  cityId: string;
  title: string;
  description: string;
  priceMinor: string;
  currency: string;
  condition: ClassifiedCondition;
  contactPhone: string;
  allowPhone: boolean;
  allowSms: boolean;
  allowWhatsapp: boolean;
};

const emptyForm = (
  categories: ClassifiedCategory[],
  cities: PublicCity[],
): ListingForm => ({
  editingId: null,
  expectedRevision: null,
  categoryId: categories[0] ? String(categories[0].id) : "",
  cityId: cities[0] ? String(cities[0].id) : "",
  title: "",
  description: "",
  priceMinor: "",
  currency: "YER",
  condition: "used",
  contactPhone: "+967",
  allowPhone: true,
  allowSms: false,
  allowWhatsapp: true,
});

function errorMessage(err: unknown): string {
  if (err instanceof ServiceError) {
    if (err.status === 401 || err.status === 403)
      return "يلزم تسجيل الدخول لإتمام هذه العملية.";
    if (err.status === 404) return "الإعلان غير متاح حاليًا.";
    if (err.status === 409)
      return "تغيرت حالة الإعلان أو تم إرسال الطلب مسبقًا. حدّث القائمة وحاول مجددًا.";
    if (err.status === 400) return "تحقق من صحة البيانات المدخلة وحاول مجددًا.";
  }
  return "تعذر الاتصال بالخدمة. حاول مرة أخرى.";
}

export function CustomerClassifiedsContent({
  client,
  session,
}: {
  client: ProductClient;
  session?: Session;
}) {
  const [tab, setTab] = useState<"browse" | "mine">("browse");
  const [categories, setCategories] = useState<ClassifiedCategory[]>([]);
  const [cities, setCities] = useState<PublicCity[]>([]);
  const [selectedCategory, setSelectedCategory] = useState<
    number | undefined
  >();
  const [selectedCity, setSelectedCity] = useState<number | undefined>();
  const [query, setQuery] = useState("");
  const [priceMinimum, setPriceMinimum] = useState("");
  const [priceMaximum, setPriceMaximum] = useState("");
  const [priceCurrency, setPriceCurrency] = useState("YER");
  const [priceFilters, setPriceFilters] = useState<ClassifiedListingFilters>({});
  const [listings, setListings] = useState<ClassifiedPublicListing[]>([]);
  const [nextAfter, setNextAfter] = useState<number | null>(null);
  const [loading, setLoading] = useState(true);
  const [selected, setSelected] = useState<ClassifiedPublicListing | null>(
    null,
  );
  const [revealed, setRevealed] = useState<{
    listingId: number;
    method: ClassifiedContactMethod;
    phone: string;
    href: string | null;
  } | null>(null);
  const revealSeq = useRef(0);
  const pendingListingCommand = useRef<PendingClassifiedCommand | null>(null);
  useEffect(() => {
    pendingListingCommand.current = readPendingClassified(session);
  }, [session]);
  const [reportOpen, setReportOpen] = useState(false);
  const [reportReason, setReportReason] =
    useState<ClassifiedReportRequest["reason"]>("spam");
  const [reportDetails, setReportDetails] = useState("");
  const [mine, setMine] = useState<ClassifiedOwnerListing[]>([]);
  const [mineNext, setMineNext] = useState<number | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const [form, setForm] = useState<ListingForm>(() => emptyForm([], []));
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const hasActivePriceFilter =
    priceFilters.minPrice !== undefined || priceFilters.maxPrice !== undefined;

  const loadMeta = useCallback(async () => {
    try {
      const [cats, cts] = await Promise.all([
        client.listClassifiedCategories(),
        client.listPublicCities(),
      ]);
      setCategories(cats);
      setCities(cts);
    } catch {
      // Non-fatal; browse still works without filter chips.
    }
  }, [client]);

  const loadBrowse = useCallback(
    async (append = false, after?: number) => {
      setLoading(true);
      setError(null);
      try {
        const page = await client.listPublicClassifiedListings({
          categoryId: selectedCategory,
          cityId: selectedCity,
          q: query.trim() || undefined,
          minPrice: priceFilters.minPrice,
          maxPrice: priceFilters.maxPrice,
          currency: priceFilters.currency,
          after,
        });
        setListings((prev) => (append ? [...prev, ...page.items] : page.items));
        setNextAfter(page.nextAfter);
      } catch (err) {
        setError(errorMessage(err));
      } finally {
        setLoading(false);
      }
    },
    [client, selectedCategory, selectedCity, query, priceFilters],
  );

  const loadMine = useCallback(
    async (append = false, after?: number) => {
      if (!session) return;
      setLoading(true);
      setError(null);
      try {
        const page = await client.listMyClassifiedListings(session, after);
        setMine((prev) => (append ? [...prev, ...page.items] : page.items));
        setMineNext(page.nextAfter);
      } catch (err) {
        setError(errorMessage(err));
      } finally {
        setLoading(false);
      }
    },
    [client, session],
  );

  useEffect(() => {
    void loadMeta();
  }, [loadMeta]);

  useEffect(() => {
    if (tab === "browse") void loadBrowse(false);
    else void loadMine(false);
  }, [tab, loadBrowse, loadMine]);

  async function onRevealContact(
    listing: ClassifiedPublicListing,
    method: ClassifiedContactMethod,
  ) {
    if (!session) {
      setError("سجّل الدخول لعرض وسيلة التواصل مع صاحب الإعلان.");
      return;
    }
    const seq = ++revealSeq.current;
    const targetListingId = listing.id;
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const res = await client.revealClassifiedListingContact(
        session,
        targetListingId,
        method,
      );
      if (seq !== revealSeq.current) return;
      const href = classifiedContactTarget(res.method, res.phone);
      setRevealed({
        listingId: targetListingId,
        method: res.method,
        phone: res.phone,
        href,
      });
      if (href) {
        try {
          await Linking.openURL(href);
        } catch {
          // Display clickable/readable phone below as fallback.
        }
      }
    } catch (err) {
      if (seq === revealSeq.current) setError(errorMessage(err));
    } finally {
      if (seq === revealSeq.current) setBusy(false);
    }
  }

  async function onSubmitReport() {
    if (!session || !selected) {
      setError("سجّل الدخول لإرسال بلاغ.");
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await client.reportClassifiedListing(session, selected.id, {
        commandId: uuid.v4(),
        reason: reportReason,
        details: reportDetails.trim(),
      });
      setNotice("تم استلام بلاغك وسيراجعه فريق التشغيل.");
      setReportOpen(false);
      setReportDetails("");
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  async function onSaveListing(submit: boolean) {
    if (!session) {
      setError("سجّل الدخول لإضافة أو تعديل إعلانك.");
      return;
    }
    if (!form.allowPhone && !form.allowSms && !form.allowWhatsapp) {
      setError("اختر وسيلة تواصل واحدة على الأقل.");
      return;
    }
    const categoryId = Number(form.categoryId);
    const cityId = Number(form.cityId);
    if (
      !Number.isSafeInteger(categoryId) ||
      categoryId <= 0 ||
      !Number.isSafeInteger(cityId) ||
      cityId <= 0
    ) {
      setError("اختر التصنيف والمدينة.");
      return;
    }
    const priceTrim = form.priceMinor.trim();
    const priceMinor = priceTrim === "" ? null : Number(priceTrim);
    if (
      priceMinor !== null &&
      (!Number.isSafeInteger(priceMinor) || priceMinor < 0)
    ) {
      setError("أدخل سعرًا صحيحًا أو اتركه فارغًا.");
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const draftPayload = {
        expectedRevision: form.expectedRevision ?? undefined,
        categoryId,
        cityId,
        title: form.title.trim(),
        description: form.description,
        priceMinor,
        currency: form.currency.trim().toUpperCase() || "YER",
        condition: form.condition,
        contactPhone: form.contactPhone.trim(),
        allowPhone: form.allowPhone,
        allowSms: form.allowSms,
        allowWhatsapp: form.allowWhatsapp,
        submit,
      };
      const existing = pendingListingCommand.current;
      const sameIntent =
        existing &&
        existing.editingId === form.editingId &&
        existing.expectedRevision === draftPayload.expectedRevision &&
        existing.categoryId === draftPayload.categoryId &&
        existing.cityId === draftPayload.cityId &&
        existing.title === draftPayload.title &&
        existing.description === draftPayload.description &&
        existing.priceMinor === draftPayload.priceMinor &&
        existing.currency === draftPayload.currency &&
        existing.condition === draftPayload.condition &&
        existing.contactPhone === draftPayload.contactPhone &&
        existing.allowPhone === draftPayload.allowPhone &&
        existing.allowSms === draftPayload.allowSms &&
        existing.allowWhatsapp === draftPayload.allowWhatsapp &&
        existing.submit === draftPayload.submit;
      const payload: PendingClassifiedCommand = sameIntent
        ? existing
        : {
            commandId: uuid.v4(),
            editingId: form.editingId,
            ...draftPayload,
          };
      pendingListingCommand.current = payload;
      savePendingClassified(session, payload);
      if (form.editingId !== null) {
        await client.updateMyClassifiedListing(
          session,
          form.editingId,
          payload,
        );
        setNotice(
          submit
            ? "تم إرسال التعديل للمراجعة مع بقاء النسخة المعتمدة ظاهرة."
            : "تم حفظ التعديل كمسودة.",
        );
      } else {
        await client.createMyClassifiedListing(session, payload);
        setNotice(
          submit
            ? "تم إرسال إعلانك للمراجعة قبل النشر."
            : "تم حفظ الإعلان كمسودة.",
        );
      }
      pendingListingCommand.current = null;
      clearPendingClassified(session);
      setFormOpen(false);
      await loadMine(false);
    } catch (err) {
      if (
        err instanceof ServiceError &&
        err.status < 500 &&
        err.status !== 408 &&
        err.status !== 429
      ) {
        pendingListingCommand.current = null;
        clearPendingClassified(session);
      }
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  async function onTransition(
    item: ClassifiedOwnerListing,
    action: "submit" | "mark_sold" | "withdraw" | "renew",
  ) {
    if (!session) return;
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await client.transitionMyClassifiedListing(session, item.id, {
        commandId: uuid.v4(),
        expectedRevision: item.revision,
        action,
      });
      setNotice("تم تحديث حالة الإعلان.");
      await loadMine(false);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  }

  function openEdit(item: ClassifiedOwnerListing) {
    setForm({
      editingId: item.id,
      expectedRevision: item.revision,
      categoryId: String(item.categoryId),
      cityId: String(item.cityId),
      title: item.title,
      description: item.description,
      priceMinor: item.priceMinor === null ? "" : String(item.priceMinor),
      currency: item.currency,
      condition: item.condition,
      contactPhone: item.contactPhone,
      allowPhone: item.allowPhone,
      allowSms: item.allowSms,
      allowWhatsapp: item.allowWhatsapp,
    });
    setFormOpen(true);
  }

  return (
    <Stack gap="md">
      <SectionTitle>السوق المفتوح</SectionTitle>
      <Body color="muted">
        إعلانات شخصية مباشرة بين المستخدمين دون دفع أو طلب متجر أو توصيل عبر
        المنصة. تظهر المدينة فقط، ويظهر رقم التواصل عند اختيارك وسيلة اتصال.
      </Body>

      <Row gap="sm" flexWrap="wrap">
        <Button
          variant={tab === "browse" ? "primary" : "secondary"}
          onPress={() => {
            revealSeq.current += 1;
            setSelected(null);
            setRevealed(null);
            setReportOpen(false);
            setTab("browse");
          }}
        >
          تصفح الإعلانات
        </Button>
        <Button
          variant={tab === "mine" ? "primary" : "secondary"}
          onPress={() => {
            revealSeq.current += 1;
            setSelected(null);
            setRevealed(null);
            setTab("mine");
          }}
        >
          إعلاناتي
        </Button>
        <Button compact variant="secondary" onPress={() => router.replace("/")}>
          العودة إلى المتاجر
        </Button>
      </Row>

      {notice ? <Banner tone="info">{notice}</Banner> : null}
      {error ? <Banner tone="danger">{error}</Banner> : null}

      {tab === "browse" ? (
        selected ? (
          <Card>
            <Stack gap="sm">
              <Row gap="sm" flexWrap="wrap">
                <Badge>{selected.categoryNameAr || "تصنيف عام"}</Badge>
                <Badge>{selected.cityName || "المدينة"}</Badge>
                <Badge>{conditionLabels[selected.condition]}</Badge>
              </Row>
              <ItemTitle>{selected.title}</ItemTitle>
              <Body>
                {selected.priceMinor !== null
                  ? formatMoney(selected.priceMinor, selected.currency)
                  : "السعر عند التواصل"}
              </Body>
              {selected.description ? (
                <Body color="muted">{selected.description}</Body>
              ) : null}

              <Stack gap="xs">
                <Body>وسائل التواصل المعتمدة:</Body>
                <Row gap="sm" flexWrap="wrap">
                  {selected.contactMethods.map((m) => (
                    <Button
                      key={m}
                      variant="primary"
                      disabled={busy}
                      onPress={() => void onRevealContact(selected, m)}
                    >
                      {methodLabels[m]}
                    </Button>
                  ))}
                </Row>
                {revealed && revealed.listingId === selected.id ? (
                  <Banner tone="info">
                    {methodLabels[revealed.method]}: {revealed.phone}
                  </Banner>
                ) : null}
              </Stack>

              <Row gap="sm" flexWrap="wrap">
                <Button
                  variant="secondary"
                  onPress={() => setReportOpen((v) => !v)}
                >
                  إبلاغ عن الإعلان
                </Button>
                <Button
                  variant="secondary"
                  onPress={() => {
                    revealSeq.current += 1;
                    setSelected(null);
                    setRevealed(null);
                    setReportOpen(false);
                  }}
                >
                  العودة إلى القائمة
                </Button>
              </Row>

              {reportOpen ? (
                <Stack gap="xs">
                  <Body>اختر سبب البلاغ:</Body>
                  <Row gap="xs" flexWrap="wrap">
                    {reportReasons.map((r) => (
                      <Button
                        key={r.value}
                        variant={
                          reportReason === r.value ? "primary" : "secondary"
                        }
                        onPress={() => setReportReason(r.value)}
                      >
                        {r.label}
                      </Button>
                    ))}
                  </Row>
                  <Field
                    label="تفاصيل إضافية (اختياري)"
                    value={reportDetails}
                    onChangeText={setReportDetails}
                  />
                  <Button
                    variant="primary"
                    disabled={busy}
                    onPress={() => void onSubmitReport()}
                  >
                    إرسال البلاغ
                  </Button>
                </Stack>
              ) : null}
            </Stack>
          </Card>
        ) : (
          <Stack gap="sm">
            <Field
              label="ابحث في الإعلانات"
              value={query}
              onChangeText={setQuery}
              placeholder="مثال: هاتف، سيارة، أثاث"
            />
            <Card>
              <Stack gap="sm">
                <ItemTitle>تحديد نطاق السعر</ItemTitle>
                <Body color="muted">
                  أدخل حدًا واحدًا أو حدين. تتم المقارنة داخل العملة المحددة.
                </Body>
                <Row gap="sm" flexWrap="wrap">
                  <Field
                    label="من"
                    accessibilityLabel="أقل سعر"
                    keyboardType="decimal-pad"
                    value={priceMinimum}
                    onChangeText={setPriceMinimum}
                    placeholder="بلا حد أدنى"
                    maxLength={32}
                  />
                  <Field
                    label="إلى"
                    accessibilityLabel="أعلى سعر"
                    keyboardType="decimal-pad"
                    value={priceMaximum}
                    onChangeText={setPriceMaximum}
                    placeholder="بلا حد أعلى"
                    maxLength={32}
                  />
                  <Field
                    label="العملة"
                    accessibilityLabel="رمز العملة"
                    value={priceCurrency}
                    onChangeText={setPriceCurrency}
                    autoCapitalize="characters"
                    maxLength={3}
                    placeholder="YER"
                    hint="استخدم رمز العملة الظاهر في الإعلان مثل YER"
                  />
                </Row>
                <Row gap="sm" flexWrap="wrap">
                  <Button
                    variant="primary"
                    onPress={() => {
                      const result = parseClassifiedPriceFilters(
                        {
                          minimum: priceMinimum,
                          maximum: priceMaximum,
                          currency: priceCurrency,
                        },
                        parseMoneyInput,
                      );
                      if (result.error) {
                        setError(result.error);
                        return;
                      }
                      setError(null);
                      setPriceCurrency(priceCurrency.trim().toUpperCase() || "YER");
                      setPriceFilters(result.filters ?? {});
                    }}
                  >
                    تطبيق السعر
                  </Button>
                  <Button
                    variant="secondary"
                    disabled={!hasActivePriceFilter && !priceMinimum && !priceMaximum}
                    onPress={() => {
                      setPriceMinimum("");
                      setPriceMaximum("");
                      setPriceCurrency("YER");
                      setPriceFilters({});
                      setError(null);
                    }}
                  >
                    مسح السعر
                  </Button>
                </Row>
                {hasActivePriceFilter ? (
                  <Body role="status" color="muted">
                    النطاق المطبق: {priceFilters.minPrice !== undefined
                      ? `من ${formatMoney(priceFilters.minPrice, priceFilters.currency ?? "YER")}`
                      : "دون حد أدنى"}{" "}
                    {priceFilters.maxPrice !== undefined
                      ? `إلى ${formatMoney(priceFilters.maxPrice, priceFilters.currency ?? "YER")}`
                      : "دون حد أعلى"}
                  </Body>
                ) : null}
              </Stack>
            </Card>
            {categories.length ? (
              <Stack gap="xs">
                <Row gap="xs" flexWrap="wrap">
                  {categories.slice(0, 8).map((c) => (
                    <Button
                      key={c.id}
                      variant={
                        selectedCategory === c.id ? "primary" : "secondary"
                      }
                      onPress={() => setSelectedCategory(selectedCategory === c.id ? undefined : c.id)}
                    >
                      {c.nameAr}
                    </Button>
                  ))}
                </Row>
                {selectedCategory !== undefined ? (
                  <Button compact variant="secondary" onPress={() => setSelectedCategory(undefined)}>
                    مسح التصنيف
                  </Button>
                ) : null}
              </Stack>
            ) : null}
            {cities.length ? (
              <Row gap="xs" flexWrap="wrap">
                <Button
                  variant={selectedCity === undefined ? "primary" : "secondary"}
                  onPress={() => setSelectedCity(undefined)}
                >
                  كل المدن
                </Button>
                {cities.map((c) => (
                  <Button
                    key={c.id}
                    variant={selectedCity === c.id ? "primary" : "secondary"}
                    onPress={() => setSelectedCity(c.id)}
                  >
                    {c.name}
                  </Button>
                ))}
              </Row>
            ) : null}

            {loading && !listings.length ? (
              <Body color="muted">جارٍ تحميل الإعلانات…</Body>
            ) : !listings.length ? (
              <EmptyState
                title="لا توجد إعلانات مطابقة حاليًا"
                description="جرّب تغيير البحث أو أضف إعلانك الأول من قسم إعلاناتي."
              />
            ) : (
              <Stack gap="sm">
                {listings.map((item) => (
                  <Pressable
                    key={item.id}
                    accessibilityRole="button"
                    accessibilityLabel={item.title}
                    onPress={() => {
                      setSelected(item);
                      setRevealed(null);
                      setReportOpen(false);
                    }}
                  >
                    <Card>
                      <Stack gap="xs">
                        <Row gap="xs" flexWrap="wrap">
                          <Badge>{item.categoryNameAr || "عام"}</Badge>
                          <Badge>{item.cityName}</Badge>
                          <Badge>{conditionLabels[item.condition]}</Badge>
                        </Row>
                        <ItemTitle>{item.title}</ItemTitle>
                        <Body>
                          {item.priceMinor !== null
                            ? formatMoney(item.priceMinor, item.currency)
                            : "السعر عند التواصل"}
                        </Body>
                      </Stack>
                    </Card>
                  </Pressable>
                ))}
                {nextAfter !== null ? (
                  <Button
                    variant="secondary"
                    disabled={loading}
                    onPress={() => void loadBrowse(true, nextAfter)}
                  >
                    عرض المزيد من الإعلانات
                  </Button>
                ) : null}
              </Stack>
            )}
          </Stack>
        )
      ) : !session ? (
        <EmptyState
          title="سجّل الدخول لإدارة إعلاناتك"
          description="ستتمكن من نشر إعلانك ومتابعة حالة المراجعة وتحديثه في أي وقت."
        />
      ) : (
        <Stack gap="sm">
          <Button
            variant="primary"
            onPress={() => {
              setForm(emptyForm(categories, cities));
              setFormOpen(true);
            }}
          >
            إضافة إعلان جديد
          </Button>

          {formOpen ? (
            <Card>
              <Stack gap="sm">
                <SectionTitle>
                  {form.editingId !== null ? "تعديل الإعلان" : "إعلان جديد"}
                </SectionTitle>
                <Field
                  label="عنوان الإعلان"
                  value={form.title}
                  onChangeText={(v) => setForm((f) => ({ ...f, title: v }))}
                />
                <Field
                  label="الوصف"
                  value={form.description}
                  onChangeText={(v) =>
                    setForm((f) => ({ ...f, description: v }))
                  }
                />
                <Field
                  label="السعر بالوحدة الصغرى (اختياري)"
                  value={form.priceMinor}
                  onChangeText={(v) =>
                    setForm((f) => ({ ...f, priceMinor: v }))
                  }
                />
                <Field
                  label="العملة"
                  value={form.currency}
                  onChangeText={(v) => setForm((f) => ({ ...f, currency: v }))}
                />
                <Field
                  label="رقم التواصل (صيغة دولية)"
                  value={form.contactPhone}
                  onChangeText={(v) =>
                    setForm((f) => ({ ...f, contactPhone: v }))
                  }
                />
                <Body>التصنيف:</Body>
                <Row gap="xs" flexWrap="wrap">
                  {categories.slice(0, 8).map((c) => (
                    <Button
                      key={c.id}
                      variant={
                        form.categoryId === String(c.id)
                          ? "primary"
                          : "secondary"
                      }
                      onPress={() =>
                        setForm((f) => ({ ...f, categoryId: String(c.id) }))
                      }
                    >
                      {c.nameAr}
                    </Button>
                  ))}
                </Row>
                <Body>المدينة:</Body>
                <Row gap="xs" flexWrap="wrap">
                  {cities.map((c) => (
                    <Button
                      key={c.id}
                      variant={
                        form.cityId === String(c.id) ? "primary" : "secondary"
                      }
                      onPress={() =>
                        setForm((f) => ({ ...f, cityId: String(c.id) }))
                      }
                    >
                      {c.name}
                    </Button>
                  ))}
                </Row>
                <Body>الحالة:</Body>
                <Row gap="xs" flexWrap="wrap">
                  {(["new", "used", "other"] as ClassifiedCondition[]).map(
                    (c) => (
                      <Button
                        key={c}
                        variant={form.condition === c ? "primary" : "secondary"}
                        onPress={() => setForm((f) => ({ ...f, condition: c }))}
                      >
                        {conditionLabels[c]}
                      </Button>
                    ),
                  )}
                </Row>
                <Body>وسائل التواصل المسموحة:</Body>
                <Row gap="xs" flexWrap="wrap">
                  <Button
                    variant={form.allowPhone ? "primary" : "secondary"}
                    onPress={() =>
                      setForm((f) => ({ ...f, allowPhone: !f.allowPhone }))
                    }
                  >
                    اتصال
                  </Button>
                  <Button
                    variant={form.allowSms ? "primary" : "secondary"}
                    onPress={() =>
                      setForm((f) => ({ ...f, allowSms: !f.allowSms }))
                    }
                  >
                    رسالة نصية
                  </Button>
                  <Button
                    variant={form.allowWhatsapp ? "primary" : "secondary"}
                    onPress={() =>
                      setForm((f) => ({
                        ...f,
                        allowWhatsapp: !f.allowWhatsapp,
                      }))
                    }
                  >
                    واتساب
                  </Button>
                </Row>
                <Row gap="sm" flexWrap="wrap">
                  <Button
                    variant="primary"
                    disabled={busy}
                    onPress={() => void onSaveListing(true)}
                  >
                    حفظ وإرسال للمراجعة
                  </Button>
                  <Button
                    variant="secondary"
                    disabled={busy}
                    onPress={() => void onSaveListing(false)}
                  >
                    حفظ كمسودة
                  </Button>
                  <Button compact variant="secondary" onPress={() => setFormOpen(false)}>
                    إلغاء
                  </Button>
                </Row>
              </Stack>
            </Card>
          ) : null}

          {!mine.length ? (
            <EmptyState
              title="لا توجد لديك إعلانات بعد"
              description="أضف أول إعلان شخصي لعرضه في السوق المفتوح بعد المراجعة."
            />
          ) : (
            <Stack gap="sm">
              {mine.map((item) => (
                <Card key={item.id}>
                  <Stack gap="xs">
                    <Row gap="xs" flexWrap="wrap">
                      <Badge>{stateLabels[item.state] ?? item.state}</Badge>
                      <Badge>{item.cityName}</Badge>
                      {item.latestRevisionState === "pending_review" ? (
                        <Badge>تعديل قيد المراجعة</Badge>
                      ) : null}
                    </Row>
                    <ItemTitle>{item.title}</ItemTitle>
                    {item.reviewNote ? (
                      <Body color="muted">
                        ملاحظة المراجعة: {item.reviewNote}
                      </Body>
                    ) : null}
                    <Row gap="xs" flexWrap="wrap">
                      {item.state !== "suspended" ? (
                        <Button
                          variant="secondary"
                          disabled={busy}
                          onPress={() => openEdit(item)}
                        >
                          تعديل
                        </Button>
                      ) : null}
                      {item.latestRevisionState === "draft" &&
                      item.state !== "suspended" ? (
                        <Button
                          variant="primary"
                          disabled={busy}
                          onPress={() => void onTransition(item, "submit")}
                        >
                          إرسال للمراجعة
                        </Button>
                      ) : null}
                      {[
                        "published",
                        "pending_review",
                        "draft",
                        "rejected",
                      ].includes(item.state) ? (
                        <Button
                          variant="secondary"
                          disabled={busy}
                          onPress={() => void onTransition(item, "mark_sold")}
                        >
                          تم البيع
                        </Button>
                      ) : null}
                      {item.state !== "withdrawn" &&
                      item.state !== "suspended" ? (
                        <Button
                          variant="secondary"
                          disabled={busy}
                          onPress={() => void onTransition(item, "withdraw")}
                        >
                          سحب الإعلان
                        </Button>
                      ) : null}
                      {item.hasApprovedRevision &&
                      ["published", "sold", "withdrawn", "expired"].includes(
                        item.state,
                      ) ? (
                        <Button
                          variant="secondary"
                          disabled={busy}
                          onPress={() => void onTransition(item, "renew")}
                        >
                          تجديد 30 يومًا
                        </Button>
                      ) : null}
                    </Row>
                  </Stack>
                </Card>
              ))}
              {mineNext !== null ? (
                <Button
                  variant="secondary"
                  disabled={loading}
                  onPress={() => void loadMine(true, mineNext)}
                >
                  عرض المزيد
                </Button>
              ) : null}
            </Stack>
          )}
        </Stack>
      )}
    </Stack>
  );
}
