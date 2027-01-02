import { useCallback, useEffect, useRef, useState } from "react";
import { Linking, Modal, Pressable, ScrollView, Text, useWindowDimensions, View } from "react-native";
import { Image as ExpoImage } from "expo-image";
import Feather from "@expo/vector-icons/Feather";
import { useDesignTheme } from "@bthwani/ui/theme";
import { radii, spacing } from "@bthwani/design-system";
import { uuid } from "expo";
import { router, useLocalSearchParams } from "expo-router";
import { CustomerOrderTabs } from "../orders/CustomerOrderTabs";
import {
  formatMoney,
  ServiceError,
  type CustomerReservation,
  type CreateReservationInput,
  type DiscoveryCategory,
  type ProductClient,
  type ReservationAvailabilityQuery,
  type ReservationOffer,
  type ReservationOfferDetail,
  type Session,
  type MerchandisingBanner,
} from "@bthwani/api-client";
import { DiscoveryBannerRail } from "../discovery/content/DiscoveryBannerRail";
import { DiscoveryReelsRail } from "../discovery/content/DiscoveryReelsRail";
import { HomeDiscoveryBannerRail } from "../discovery/content/HomeDiscoveryBannerRail";
import {
  clearPendingReservation,
  readPendingReservation,
  savePendingReservation,
} from "./reservation-checkpoint";
import {
  Banner,
  Badge,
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

type Form = {
  startDate: string;
  endDate: string;
  time: string;
  quantity: string;
  contactName: string;
  phone: string;
  consent: boolean;
};
const reservationReelTargets = ["reservation_offer"] as const;
const emptyForm = (): Form => ({
  startDate: "",
  endDate: "",
  time: "",
  quantity: "1",
  contactName: "",
  phone: "+967",
  consent: false,
});

function validCalendarDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

function formatDate(value: string, timeZone: string, includeTime = false) {
  try {
    return new Intl.DateTimeFormat("ar-YE", {
      dateStyle: "medium",
      ...(includeTime ? { timeStyle: "short" as const } : {}),
      timeZone,
    }).format(new Date(value));
  } catch {
    return value;
  }
}

function formatRange(
  start: string,
  end: string,
  timeZone: string,
  dateOnly: boolean,
) {
  return `${formatDate(start, timeZone, !dateOnly)} – ${formatDate(end, timeZone, !dateOnly)}`;
}

function reservationStatus(state: CustomerReservation["state"]) {
  switch (state) {
    case "requested":
      return "بانتظار موافقة التاجر";
    case "confirmed":
      return "مؤكد";
    case "declined":
      return "لم يقبل التاجر الطلب";
    case "cancelled":
      return "ملغي";
  }
}

function reservationPriority(state: CustomerReservation["state"]) {
  switch (state) {
    case "requested":
      return 0;
    case "confirmed":
      return 1;
    case "declined":
      return 2;
    case "cancelled":
      return 3;
  }
}

function offerPrice(
  offer: Pick<
    ReservationOffer,
    "unitPriceMinor" | "currency" | "priceUnit" | "appointmentDurationMinutes"
  >,
) {
  const unit =
    offer.priceUnit === "day"
      ? "لليوم"
      : offer.priceUnit === "hour"
        ? "للساعة"
        : "للحجز";
  const duration =
    offer.priceUnit === "hour" && offer.appointmentDurationMinutes
      ? ` · ${offer.appointmentDurationMinutes / 60} ساعة`
      : "";
  return `${formatMoney(offer.unitPriceMinor, offer.currency)} ${unit}${duration}`;
}

function requestError(error: unknown) {
  if (error instanceof ServiceError) {
    if (error.status === 401 || error.status === 403)
      return "يلزم تسجيل الدخول وإكمال بيانات الحساب قبل إرسال طلب الحجز.";
    if (error.status === 404) return "لم يعد هذا العرض متاحًا. اختر عرضًا آخر.";
    if (error.status === 409)
      return "تغيّرت شروط العرض أو لم تعد السعة متاحة. حدّث الصفحة وراجع العرض ثم أرسل طلب حجز جديد.";
    if (error.status >= 500)
      return "لم يصل تأكيد الإرسال. أعد المحاولة لإعادة إرسال الطلب نفسه بأمان.";
  }
  return "تعذر إكمال الطلب. تحقّق من الاتصال ثم أعد المحاولة.";
}

function reservationCategoryIcon(name: string): keyof typeof Feather.glyphMap {
  if (name.includes("فندق") || name.includes("شقق")) return "home";
  if (name.includes("شالي") || name.includes("مسبح")) return "sun";
  if (name.includes("مزرع") || name.includes("منتزه") || name.includes("حديق")) return "compass";
  if (name.includes("قاع") || name.includes("صالة") || name.includes("مناسب")) return "calendar";
  if (name.includes("فرق") || name.includes("موسيق")) return "music";
  if (name.includes("طيرمان")) return "coffee";
  return "grid";
}

function reservationCategoryPalette(name: string): { bg: string; fg: string } {
  if (name.includes("فندق") || name.includes("شقق")) return { bg: "#0F172A", fg: "#BAE6FD" };
  if (name.includes("شالي") || name.includes("مسبح")) return { bg: "#0F766E", fg: "#CCFBF1" };
  if (name.includes("مزرع") || name.includes("منتزه") || name.includes("حديق")) return { bg: "#15803D", fg: "#DCFCE7" };
  if (name.includes("قاع") || name.includes("صالة") || name.includes("مناسب")) return { bg: "#4338CA", fg: "#E0E7FF" };
  if (name.includes("طيرمان")) return { bg: "#92400E", fg: "#FEF3C7" };
  return { bg: "#0F766E", fg: "#CCFBF1" };
}

function reservationDateOptions(count = 10): { iso: string; label: string }[] {
  const out: { iso: string; label: string }[] = [];
  const base = new Date();
  const weekdayFmt = new Intl.DateTimeFormat("ar-YE", { weekday: "short", day: "numeric", month: "numeric" });
  for (let i = 0; i < count; i++) {
    const d = new Date(base.getFullYear(), base.getMonth(), base.getDate() + i);
    const iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
    const label = i === 0 ? "اليوم" : i === 1 ? "غدًا" : weekdayFmt.format(d);
    out.push({ iso, label });
  }
  return out;
}

function addDaysIso(iso: string, days: number): string {
  if (!validCalendarDate(iso)) return "";
  const d = new Date(`${iso}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

function offerPriceRange(offer: ReservationOffer): string {
  const min = offer.priceMinMinor ?? offer.unitPriceMinor;
  const max = offer.priceMaxMinor ?? offer.unitPriceMinor;
  if (min < max) {
    return `${formatMoney(min, offer.currency)} – ${formatMoney(max, offer.currency)}`;
  }
  return offerPrice(offer);
}

function estimateReservationTotal(
  offer: ReservationOfferDetail,
  form: Form,
  unitPriceOverride?: number,
): number | null {
  const qty = Number(form.quantity);
  if (!Number.isInteger(qty) || qty < 1) return null;
  const price = unitPriceOverride ?? offer.unitPriceMinor;
  if (offer.mode === "date_range") {
    if (!validCalendarDate(form.startDate) || !validCalendarDate(form.endDate)) return null;
    const days = Math.round(
      (Date.parse(`${form.endDate}T00:00:00Z`) - Date.parse(`${form.startDate}T00:00:00Z`)) / 86_400_000,
    );
    if (days < 1) return null;
    return days * price * qty;
  }
  return price * qty;
}

export function CustomerReservationsContent({
  client,
  session,
  directOffer,
  directOfferInvalid=false,
}: {
  client: ProductClient;
  session?: Session;
  directOffer?: { storeId: number; offerId: number };
  directOfferInvalid?:boolean;
}) {
  const directStoreId=directOffer?.storeId;
  const directOfferId=directOffer?.offerId;
  const [banners,setBanners]=useState<MerchandisingBanner[]>([]);
  const [directOfferState,setDirectOfferState]=useState<'loading'|'ready'|'unavailable'|'invalid'|'failed'>(directOfferInvalid?'invalid':directOffer?'loading':'ready');
  const [directOfferRetry,setDirectOfferRetry]=useState(0);
  const directOfferRequest=useRef(0);
  const [offerOpened,setOfferOpened]=useState(false);
  const [openingBannerOffer,setOpeningBannerOffer]=useState(false);
  const [bannerOfferFailure,setBannerOfferFailure]=useState<{storeId:number;offerId:number}|null>(null);
  const bannerOpeningRef=useRef(false);
  const [offers, setOffers] = useState<ReservationOffer[] | null>(null);
  const [categories, setCategories] = useState<DiscoveryCategory[] | null>(null);
  const [categoryError, setCategoryError] = useState(false);
  const [categoryId, setCategoryId] = useState<number | null>(null);
  const [offerSearch, setOfferSearch] = useState('');
  const [appliedSearch, setAppliedSearch] = useState('');
  const [offerNextAfter, setOfferNextAfter] = useState(0);
  const [offerLoadingMore, setOfferLoadingMore] = useState(false);
  const [reservations, setReservations] = useState<
    CustomerReservation[] | null
  >(null);
  const [nextAfter, setNextAfter] = useState(0);
  const [loadedOffset, setLoadedOffset] = useState(0);
  const [loadingMore, setLoadingMore] = useState(false);
  const [selected, setSelected] = useState<ReservationOfferDetail | null>(null);
  const [form, setForm] = useState<Form>(emptyForm);
  const [busy, setBusy] = useState(false);
  const [loadingOffer, setLoadingOffer] = useState<number | null>(null);
  const [reservationsReadFailed, setReservationsReadFailed] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [cancelId, setCancelId] = useState<number | null>(null);
  const { tab: routeTab } = useLocalSearchParams<{ tab?: string }>();
  const bookingsView = routeTab === "bookings";
  const [detailTab, setDetailTab] = useState<"book" | "details">("book");
  const [dealsOnly, setDealsOnly] = useState(false);
  const [selectedPackageId, setSelectedPackageId] = useState<number | null>(null);
  const [showAllPackages, setShowAllPackages] = useState(false);
  const [allCategoriesOpen, setAllCategoriesOpen] = useState(false);
  const quickDates = reservationDateOptions(10);
  const { width } = useWindowDimensions();
  const theme = useDesignTheme();
  const offerColumns = width >= 900 ? 3 : width >= 340 ? 2 : 1;
  const pendingCommand = useRef<CreateReservationInput | null>(null);
  const [hasPendingRetry, setHasPendingRetry] = useState(false);
  useEffect(() => {
    const saved = readPendingReservation(session);
    if (saved) {
      pendingCommand.current = saved;
      setHasPendingRetry(true);
    } else {
      pendingCommand.current = null;
      setHasPendingRetry(false);
    }
  }, [session]);
  const generation = useRef(0);
  const offerGeneration = useRef(0);
  const offerFilter = useRef<{ categoryId: number | null; query: string }>({ categoryId: null, query: "" });

  const refresh = useCallback(async () => {
    const current = ++generation.current;
    setError("");
    setReservationsReadFailed(false);
    const selectedFilter = offerFilter.current;
    const offerRequest = ++offerGeneration.current;
    setOffers(null);
    const [offerResult, reservationResult, categoryResult] = await Promise.allSettled([
      client.publicReservationOffers({ ...(selectedFilter.categoryId !== null ? { categoryId: selectedFilter.categoryId } : {}), ...(selectedFilter.query ? { query: selectedFilter.query } : {}) }),
      session ? client.customerReservations(session, 0) : Promise.resolve({ items: [], nextAfter: 0 }),
      client.publicDiscoveryCategories(),
    ]);
    if (current !== generation.current) return;
    if (offerRequest === offerGeneration.current) {
      if (offerResult.status === "fulfilled") {
        setOffers(offerResult.value.items);
        setOfferNextAfter(offerResult.value.nextAfter);
      } else {
        setOffers([]);
        setError("تعذر تحميل العروض. أعد المحاولة أو استخدم البحث مجددًا.");
      }
      if (categoryResult.status === "fulfilled") {
        const reservationCategories = categoryResult.value.filter((row) => row.destination === "reservations");
        setCategories(reservationCategories);
        setCategoryError(false);
        if (selectedFilter.categoryId !== null && !reservationCategories.some((row) => row.id === selectedFilter.categoryId && row.active && (row.parentId === null || reservationCategories.some((parent) => parent.id === row.parentId && parent.active)))) {
          offerFilter.current = { categoryId: null, query: selectedFilter.query };
          setCategoryId(null);
          setError("تغير التصنيف المختار. أُعيدت القائمة إلى جميع العروض.");
          const fallback = await client.publicReservationOffers(selectedFilter.query ? { query: selectedFilter.query } : {});
          if (offerRequest === offerGeneration.current) {
            setOffers(fallback.items);
            setOfferNextAfter(fallback.nextAfter);
          }
        }
      } else {
        setCategories([]);
        setCategoryError(true);
      }
    }
    if (reservationResult.status === "fulfilled") {
      setReservations(reservationResult.value.items);
      setNextAfter(reservationResult.value.nextAfter);
      setLoadedOffset(0);
      setReservationsReadFailed(false);
    } else {
      setReservationsReadFailed(true);
    }
    if (reservationResult.status === "rejected") {
      setError(offerResult.status === "rejected" ? "تعذر تحميل العروض وحجوزاتك. أعد المحاولة." : "تعذر تحميل حجوزاتك. أعد المحاولة.");
    }
  }, [client, session]);

  useEffect(() => {
    void refresh();
    return () => {
      generation.current += 1;
    };
  }, [refresh]);

  useEffect(()=>{
    let live=true;
    void client.publishedBanners('reservations').then(items=>{if(live)setBanners(items)}).catch(()=>{if(live)setBanners([])});
    return ()=>{live=false};
  },[client]);

  useEffect(()=>{
    if(!directStoreId||!directOfferId)return;
    let live=true;
    const request=directOfferRetry;
    directOfferRequest.current=request;
    setDirectOfferState('loading');
    void client.publicReservationOffer(directOfferId).then(detail=>{
      if(!live||directOfferRequest.current!==request)return;
      if(detail.storeId!==directStoreId){setDirectOfferState('unavailable');return;}
      setSelected(detail);setForm(emptyForm());setNotice('');setError('');setDirectOfferState('ready');
      setOfferOpened(true);
    }).catch(reason=>{if(live&&directOfferRequest.current===request)setDirectOfferState(reason instanceof ServiceError&&reason.status===404?'unavailable':'failed')});
    return ()=>{live=false};
  },[client,directOfferId,directStoreId,directOfferRetry]);

  async function openReservationBannerOffer(storeId:number,offerId:number){
    if(bannerOpeningRef.current)return;
    bannerOpeningRef.current=true;
    setOpeningBannerOffer(true);setBannerOfferFailure(null);setNotice('');setError('');
    try{
      const detail=await client.publicReservationOffer(offerId);
      if(detail.storeId!==storeId)throw new ServiceError(404);
      setSelected(detail);setForm(emptyForm());setOfferOpened(true);
    }catch{
      setBannerOfferFailure({storeId,offerId});
    }finally{bannerOpeningRef.current=false;setOpeningBannerOffer(false)}
  }

  async function applyOfferFilter(nextCategoryId: number | null, nextQuery: string) {
    offerFilter.current = { categoryId: nextCategoryId, query: nextQuery.trim() };
    setCategoryId(nextCategoryId);
    setAppliedSearch(nextQuery.trim());
    setOffers(null);
    setOfferNextAfter(0);
    const request = ++offerGeneration.current;
    setError("");
    try {
      const page = await client.publicReservationOffers({ ...(nextCategoryId !== null ? { categoryId: nextCategoryId } : {}), ...(nextQuery.trim() ? { query: nextQuery.trim() } : {}) });
      if (request !== offerGeneration.current) return;
      setOffers(page.items);
      setOfferNextAfter(page.nextAfter);
    } catch {
      if (request === offerGeneration.current) { setOffers([]); setError("تعذر تحميل نتائج العروض. أعد المحاولة."); }
    }
  }

  async function loadMoreOffers() {
    if (offerLoadingMore || offerNextAfter === 0) return;
    const request = offerGeneration.current;
    setOfferLoadingMore(true);
    try {
      const page = await client.publicReservationOffers({ after: offerNextAfter, ...(offerFilter.current.categoryId !== null ? { categoryId: offerFilter.current.categoryId } : {}), ...(offerFilter.current.query ? { query: offerFilter.current.query } : {}) });
      if (request !== offerGeneration.current) return;
      setOffers((current) => [...(current ?? []), ...page.items]);
      setOfferNextAfter(page.nextAfter);
    } catch {
      if (request === offerGeneration.current) setError("تعذر تحميل المزيد من العروض. أعد المحاولة.");
    } finally {
      setOfferLoadingMore(false);
    }
  }

  async function loadMoreReservations() {
    if (!session || loadingMore || nextAfter <= loadedOffset) return;
    const targetOffset = nextAfter;
    setLoadingMore(true);
    setError("");
    try {
      const page = await client.customerReservations(session, targetOffset);
      setReservations((current) => {
        const merged = new Map((current ?? []).map((item) => [item.id, item]));
        for (const item of page.items) merged.set(item.id, item);
        return Array.from(merged.values());
      });
      setNextAfter(page.nextAfter);
      setLoadedOffset(targetOffset);
    } catch {
      setError("تعذر تحميل المزيد من الحجوزات. أعد المحاولة.");
    } finally {
      setLoadingMore(false);
    }
  }

  async function openOffer(offer: ReservationOffer) {
    setLoadingOffer(offer.id);
    setError("");
    try {
      const detail = await client.publicReservationOffer(offer.id);
      setSelected(detail);
      setForm(emptyForm());
      setOfferOpened(true);
      setNotice("");
      pendingCommand.current = null;
    } catch {
      setError("تعذر فتح تفاصيل العرض. أعد المحاولة.");
    } finally {
      setLoadingOffer(null);
    }
  }

  async function submitRequest() {
    if (!selected) return;
    if (!session) {
      setError("سجّل الدخول من إدارة الحساب لإرسال طلب الحجز.");
      return;
    }
    const quantity = Number(form.quantity);
    const validShared =
      Number.isSafeInteger(quantity) &&
      quantity >= 1 &&
      quantity <= selected.capacity &&
      !!form.contactName.trim() &&
      /^\+[1-9][0-9]{7,14}$/.test(form.phone.trim()) &&
      form.consent;
    const validDateRange =
      selected.mode === "date_range" &&
      validCalendarDate(form.startDate) &&
      validCalendarDate(form.endDate) &&
      form.endDate > form.startDate;
    const startLocal = `${form.startDate}T${form.time}`;
    const validAppointment =
      selected.mode === "appointment" &&
      validCalendarDate(form.startDate) &&
      /^\d{2}:\d{2}$/.test(form.time) &&
      Number(form.time.slice(0, 2)) <= 23 &&
      Number(form.time.slice(3, 5)) <= 59;
    if (
      !validShared ||
      (selected.mode === "date_range" && !validDateRange) ||
      (selected.mode === "appointment" && !validAppointment)
    ) {
      setError(
        "أكمل بيانات الموعد والكمية ورقم الهاتف، ثم وافق على مشاركة رقمك مع التاجر.",
      );
      return;
    }

    const replaying = pendingCommand.current !== null;
    const command = pendingCommand.current ?? {
      requestId: uuid.v4(),
      offerId: selected.id,
      expectedOfferRevision: selected.revision,
      mode: selected.mode,
      startDate: selected.mode === "date_range" ? form.startDate : null,
      endDate: selected.mode === "date_range" ? form.endDate : null,
      startLocal: selected.mode === "appointment" ? startLocal : null,
      quantity,
      contactName: form.contactName.trim(),
      phone: form.phone.trim(),
      contactConsentVersion: "reservation-contact-v1" as const,
    };
    pendingCommand.current = command;
    savePendingReservation(session, command);
    setHasPendingRetry(true);
    setBusy(true);
    setError("");
    setNotice("");
    try {
      if (!replaying) {
        let availabilityQuery: ReservationAvailabilityQuery | null = null;
        if (
          command.mode === "date_range" &&
          command.startDate &&
          command.endDate
        ) {
          availabilityQuery = {
            mode: command.mode,
            quantity: command.quantity,
            startDate: command.startDate,
            endDate: command.endDate,
          };
        } else if (command.mode === "appointment" && command.startLocal) {
          availabilityQuery = {
            mode: command.mode,
            quantity: command.quantity,
            startLocal: command.startLocal,
          };
        }
        if (!availabilityQuery) {
          pendingCommand.current = null;
          clearPendingReservation(session);
          setHasPendingRetry(false);
          setError("تعذر استعادة بيانات الفترة. اختر الموعد من جديد.");
          return;
        }
        const availability = await client.publicReservationAvailability(
          selected.id,
          availabilityQuery,
        );
        if (!availability.available) {
          pendingCommand.current = null;
          clearPendingReservation(session);
          setHasPendingRetry(false);
          setError(
            "لا تتوفر السعة لهذه المدة حاليًا. اختر مدة أخرى أو تواصل مع التاجر.",
          );
          return;
        }
      }
      await client.createCustomerReservation(session, command);
      pendingCommand.current = null;
      clearPendingReservation(session);
      setHasPendingRetry(false);
      setNotice(
        "تم إرسال طلب الحجز إلى التاجر. لا يوجد دفع عند الإرسال، ويصبح الحجز مؤكدًا بعد موافقة التاجر.",
      );
      setSelected(null);
      setForm(emptyForm());
      await refresh();
    } catch (reason) {
      if (
        reason instanceof ServiceError &&
        reason.status < 500 &&
        reason.status !== 408 &&
        reason.status !== 429
      ) {
        pendingCommand.current = null;
        clearPendingReservation(session);
        setHasPendingRetry(false);
      }
      setError(requestError(reason));
    } finally {
      setBusy(false);
    }
  }

  async function retryPendingReservation() {
    const command = pendingCommand.current;
    if (!session || !command) return;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      await client.createCustomerReservation(session, command);
      pendingCommand.current = null;
      clearPendingReservation(session);
      setHasPendingRetry(false);
      setNotice(
        "تم إرسال طلب الحجز المعلّق بأمان بالمعرّف نفسه. يصبح مؤكدًا بعد موافقة التاجر.",
      );
      setSelected(null);
      setForm(emptyForm());
      await refresh();
    } catch (reason) {
      if (
        reason instanceof ServiceError &&
        reason.status < 500 &&
        reason.status !== 408 &&
        reason.status !== 429
      ) {
        pendingCommand.current = null;
        clearPendingReservation(session);
        setHasPendingRetry(false);
      }
      setError(requestError(reason));
    } finally {
      setBusy(false);
    }
  }

  async function cancelReservation(id: number, revision: string) {
    if (!session) return;
    setBusy(true);
    setError("");
    try {
      await client.cancelCustomerReservation(session, id, {
        requestId: uuid.v4(),
        expectedRevision: revision,
      });
      setCancelId(null);
      setNotice("تم إلغاء طلب الحجز.");
      await refresh();
    } catch {
      setError("تعذر إلغاء الحجز. حدّث القائمة وتحقق من حالته.");
    } finally {
      setBusy(false);
    }
  }

  const selectedFormLocked = busy || pendingCommand.current !== null;
  const activeParentId = categoryId === null ? null : categories?.find((row) => row.id === categoryId)?.parentId ?? categoryId;
  const orderedReservations =
    reservations === null
      ? null
      : [...reservations].sort(
          (first, second) =>
            reservationPriority(first.state) -
            reservationPriority(second.state),
        );
  return (
    <Stack gap="lg">
      {!selected&&!bookingsView&&!openingBannerOffer&&banners.length?<HomeDiscoveryBannerRail banners={banners} imageUri={(id,digest)=>client.publicBannerImageUri(id,digest,'reservations')}
       onOpen={banner=>{
        if(banner.destination.kind==='reservation_offer'&&banner.destination.offerId&&banner.destination.storeId){
          void openReservationBannerOffer(banner.destination.storeId,banner.destination.offerId);
        }
       }}/>:null}
      {openingBannerOffer?<Body role="status">جارٍ فتح عرض الحجز…</Body>:null}
      {bannerOfferFailure?<Banner tone="warning"><Body>تعذّر فتح هذا العرض. يمكنك إعادة المحاولة أو متابعة قائمة العروض الحالية.</Body>
       <Row gap="sm" flexWrap="wrap"><Button variant="secondary" onPress={()=>void openReservationBannerOffer(bannerOfferFailure.storeId,bannerOfferFailure.offerId)}>إعادة فتح العرض</Button>
        <Button compact variant="secondary" onPress={()=>setBannerOfferFailure(null)}>تصفّح العروض الحالية</Button></Row></Banner>:null}
      {selected&&offerOpened?<Body role="status">تم فتح تفاصيل عرض {selected.title}.</Body>:null}
      {directOfferState==='loading'?<Body role="status">جارٍ فتح عرض الحجز…</Body>:null}
      {directOfferState==='unavailable'||directOfferState==='invalid'?<Banner tone="warning"><Body>{directOfferState==='invalid'?'رابط عرض الحجز غير مكتمل أو غير صالح.':'لم يعد عرض الحجز المطلوب متاحًا.'} يمكنك متابعة استعراض العروض الحالية.</Body>
       <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{reservations:'1'}})}>عرض العروض الحالية</Button></Banner>:null}
      {directOfferState==='failed'?<Banner tone="warning"><Body>تعذّر تحميل عرض الحجز الآن. أعد المحاولة أو تابع العروض الحالية.</Body>
       <Row gap="sm" flexWrap="wrap"><Button variant="secondary" onPress={()=>setDirectOfferRetry(value=>value+1)}>إعادة تحميل العرض</Button>
        <Button compact variant="secondary" onPress={()=>router.replace({pathname:'/',params:{reservations:'1'}})}>عرض العروض الحالية</Button></Row></Banner>:null}
      {!selected ? null : (
        <Stack gap="xs">
          <SectionTitle>العروض والحجوزات</SectionTitle>
        </Stack>
      )}
      {bookingsView && !selected ? (
        <Stack gap="md">
          <SectionTitle>طلباتي</SectionTitle>
          <CustomerOrderTabs active="bookings" disabled={busy} />
        </Stack>
      ) : null}
      {notice ? (
        <Banner tone="success">
          <Stack gap="xs">
            <Body>{notice}</Body>
            {!bookingsView && session ? (
              <Button compact variant="secondary" onPress={() => router.replace({ pathname: "/", params: { reservations: "1", tab: "bookings" } })}>
                عرض حجوزاتي في طلباتي
              </Button>
            ) : null}
          </Stack>
        </Banner>
      ) : null}
      {error ? <Banner tone="warning">{error}</Banner> : null}
      {hasPendingRetry && session ? (
        <Banner tone="warning">
          <Stack gap="xs">
            <Body>
              يوجد طلب حجز لم تتأكد نتيجته بعد. أعد إرساله بالمعرّف نفسه لتجنب إنشاء حجز ثانٍ.
            </Body>
            <Button
              compact
              variant="secondary"
              disabled={busy}
              onPress={() => void retryPendingReservation()}
            >
              إعادة إرسال طلب الحجز المعلّق
            </Button>
          </Stack>
        </Banner>
      ) : null}

      {selected ? (
        <Card padding="md" gap="md">
          {(() => {
            const palette = reservationCategoryPalette(selected.categoryName);
            return (
              <View
                style={{
                  borderRadius: radii.control,
                  overflow: "hidden",
                  backgroundColor: palette.bg,
                }}
              >
                {selected.coverImageUrl ? (
                  <ExpoImage
                    source={{ uri: selected.coverImageUrl }}
                    accessibilityLabel={selected.title}
                    contentFit="cover"
                    style={{ width: "100%", height: 170 }}
                  />
                ) : null}
                <View
                  style={{
                    backgroundColor: palette.bg,
                    padding: spacing.md,
                    flexDirection: "row",
                    alignItems: "center",
                    justifyContent: "space-between",
                    gap: spacing.sm,
                  }}
                >
                  <Row alignItems="center" gap="sm" flex={1}>
                    <Feather name={reservationCategoryIcon(selected.categoryName)} size={24} color={palette.fg} accessible={false} />
                    <Stack gap="xxs" flex={1}>
                      <Text style={{ color: palette.fg, fontSize: 17, fontWeight: "800" }}>{selected.title}</Text>
                      <Text style={{ color: palette.fg, fontSize: 13, opacity: 0.9 }}>
                        {selected.storeName} · {selected.categoryName} · {selected.city}
                      </Text>
                    </Stack>
                  </Row>
                  <Badge tone="accent">
                    {selected.mode === "date_range" ? "إقامة" : "موعد"}
                  </Badge>
                </View>
              </View>
            );
          })()}
          <Row alignItems="center" justifyContent="space-between" gap="sm">
            <Body emphasis="strong" color="accent">{offerPrice(selected)}</Body>
            <Badge tone="neutral">السعة {selected.capacity}</Badge>
          </Row>
          <Row gap="xs">
            <Button
              flex={1}
              compact
              selected={detailTab === "book"}
              variant={detailTab === "book" ? "tonal" : "secondary"}
              onPress={() => setDetailTab("book")}
            >
              الحجز
            </Button>
            <Button
              flex={1}
              compact
              selected={detailTab === "details"}
              variant={detailTab === "details" ? "tonal" : "secondary"}
              onPress={() => setDetailTab("details")}
            >
              التفاصيل والشروط
            </Button>
          </Row>
          {detailTab === "details" ? (
            <Stack gap="sm">
              {selected.roomsSummary ? (
                <Row alignItems="center" gap="sm" padding="md" background="tint" radius="card">
                  <Feather name="layout" size={18} color={theme.accent} accessible={false} />
                  <Body emphasis="strong">{selected.roomsSummary}</Body>
                </Row>
              ) : null}
              {selected.amenities && selected.amenities.length > 0 ? (
                <Stack background="surface" radius="card" padding="md" gap="xs" borderWidth={1} borderColor="border">
                  <Body emphasis="strong">وسائل الراحة والمرافق</Body>
                  <Row gap="xs" flexWrap="wrap">
                    {selected.amenities.map((amenity) => (
                      <Badge key={amenity} tone="neutral">{amenity}</Badge>
                    ))}
                  </Row>
                </Stack>
              ) : null}
              {selected.bookingDepositMinor != null && selected.bookingDepositMinor > 0 ? (
                <Stack background="tint" radius="card" padding="md" gap="xxs">
                  <Body emphasis="strong">العربون</Body>
                  <Body emphasis="strong" color="accent">{formatMoney(selected.bookingDepositMinor, selected.currency)}</Body>
                  <Body size="caption" color="muted">لتثبيت الحجز وفق سياسة الإلغاء الموضّحة أدناه.</Body>
                </Stack>
              ) : null}
              {(selected.securityDepositMinor != null && selected.securityDepositMinor > 0) || selected.securityDepositNote ? (
                <Stack background="surface" radius="card" padding="md" gap="xxs" borderWidth={1} borderColor="border">
                  <Body emphasis="strong">التأمين على الممتلكات</Body>
                  {selected.securityDepositMinor != null && selected.securityDepositMinor > 0 ? (
                    <Body emphasis="strong">{formatMoney(selected.securityDepositMinor, selected.currency)}</Body>
                  ) : null}
                  {selected.securityDepositNote ? (
                    <Body size="caption" color="muted">{selected.securityDepositNote}</Body>
                  ) : null}
                </Stack>
              ) : null}
              {selected.weekendSurchargeMinor != null && selected.weekendSurchargeMinor > 0 ? (
                <Row alignItems="center" justifyContent="space-between" gap="sm" padding="md" background="surface" radius="card" borderWidth={1} borderColor="border">
                  <Body emphasis="strong">زيادة نهاية الأسبوع (الخميس والجمعة)</Body>
                  <Body emphasis="strong" color="warning">+{formatMoney(selected.weekendSurchargeMinor, selected.currency)}</Body>
                </Row>
              ) : null}
              {selected.extraGuestFeeMinor != null && selected.extraGuestFeeMinor > 0 ? (
                <Row alignItems="center" justifyContent="space-between" gap="sm" padding="md" background="surface" radius="card" borderWidth={1} borderColor="border">
                  <Body emphasis="strong">رسوم الشخص الإضافي</Body>
                  <Body emphasis="strong">{formatMoney(selected.extraGuestFeeMinor, selected.currency)}</Body>
                </Row>
              ) : null}
              {selected.lateCheckoutFeeMinor != null && selected.lateCheckoutFeeMinor > 0 ? (
                <Row alignItems="center" justifyContent="space-between" gap="sm" padding="md" background="surface" radius="card" borderWidth={1} borderColor="border">
                  <Body emphasis="strong">رسوم التأخير بالخروج</Body>
                  <Body emphasis="strong">{formatMoney(selected.lateCheckoutFeeMinor, selected.currency)}</Body>
                </Row>
              ) : null}
              {selected.childrenPolicy ? (
                <Stack background="surface" radius="card" padding="md" gap="xxs" borderWidth={1} borderColor="border">
                  <Body emphasis="strong">سياسة الأطفال</Body>
                  <Body size="caption" color="muted">{selected.childrenPolicy}</Body>
                </Stack>
              ) : null}
              {selected.locationLat != null && selected.locationLng != null ? (
                <Button
                  compact
                  variant="secondary"
                  onPress={() => void Linking.openURL(`https://www.google.com/maps/search/?api=1&query=${selected.locationLat},${selected.locationLng}`)}
                >
                  <Row alignItems="center" gap="xs">
                    <Feather name="map-pin" size={16} color={theme.accent} accessible={false} />
                    <Body color="accent" emphasis="strong">فتح الموقع على الخريطة</Body>
                  </Row>
                </Button>
              ) : null}
              {selected.description ? (
                <Stack background="tint" radius="card" padding="md" gap="xs">
                  <Body emphasis="strong">وصف العرض</Body>
                  <Body>{selected.description}</Body>
                </Stack>
              ) : null}
              <Stack background="tint" radius="card" padding="md" gap="xs">
                <Body emphasis="strong">شروط الحجز</Body>
                <Body>{selected.terms}</Body>
              </Stack>
            </Stack>
          ) : null}
          {detailTab === "book" ? <>
          {selected.packages && selected.packages.length > 0 ? (
            <Stack gap="xs" padding="sm" background="surface" radius="control" borderWidth={1} borderColor="border">
              <Row alignItems="center" gap="xs">
                <Badge tone="accent">1</Badge>
                <Body emphasis="strong">اختر الباقة</Body>
              </Row>
              {(showAllPackages ? selected.packages : selected.packages.slice(0, 3)).map((pkg, idx) => {
                const isSelected = (selectedPackageId ?? selected.packages?.[0]?.id) === pkg.id;
                return (
                  <Pressable
                    key={pkg.id}
                    accessibilityRole="radio"
                    accessibilityState={{ selected: isSelected }}
                    onPress={() => setSelectedPackageId(pkg.id)}
                    style={{
                      padding: spacing.sm,
                      borderRadius: radii.control,
                      borderWidth: isSelected ? 2 : 1,
                      borderColor: isSelected ? theme.accent : theme.border,
                      backgroundColor: isSelected ? theme.tint : theme.surface,
                      gap: 4,
                    }}
                  >
                    <Row alignItems="center" justifyContent="space-between" gap="sm">
                      <Stack gap="xxs" flex={1}>
                        <Body emphasis="strong">{pkg.title}</Body>
                        {pkg.timeWindow ? <Body size="caption" color="muted">{pkg.timeWindow}</Body> : null}
                        {pkg.maxGuests ? <Body size="caption" color="muted">{`حتى ${pkg.maxGuests} أشخاص`}</Body> : null}
                        {pkg.loyaltyPoints != null && pkg.loyaltyPoints > 0 ? (
                          <Body size="caption" color="warning">{`★ نقاط الولاء ${pkg.loyaltyPoints.toFixed(2)}`}</Body>
                        ) : null}
                      </Stack>
                      <Stack alignItems="flex-end" gap="xxs">
                        <Body emphasis="strong" color="accent">{formatMoney(pkg.priceMinor, selected.currency)}</Body>
                        {pkg.originalPriceMinor && pkg.originalPriceMinor > pkg.priceMinor ? (
                          <Text style={{ fontSize: 11, color: theme.muted, textDecorationLine: "line-through" }}>
                            {formatMoney(pkg.originalPriceMinor, selected.currency)}
                          </Text>
                        ) : null}
                        {pkg.discountPercent ? <Badge tone="success">{`خصم ${pkg.discountPercent}%`}</Badge> : null}
                      </Stack>
                    </Row>
                  </Pressable>
                );
              })}
              {selected.packages.length > 3 ? (
                <Button compact variant="secondary" onPress={() => setShowAllPackages((v) => !v)}>
                  {showAllPackages ? "عرض أقل" : `عرض كل الباقات (${selected.packages.length})`}
                </Button>
              ) : null}
            </Stack>
          ) : null}
          <Stack gap="sm" padding="sm" background="surface" radius="control" borderWidth={1} borderColor="border">
            <Row alignItems="center" gap="xs">
              <Badge tone="accent">{selected.packages && selected.packages.length > 0 ? "2" : "1"}</Badge>
              <Body emphasis="strong">{selected.mode === "date_range" ? "التاريخ والمدة" : "تاريخ ووقت الموعد"}</Body>
            </Row>
            <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 6, paddingVertical: 2 }}>
              {quickDates.map((d) => {
                const chosen = form.startDate === d.iso;
                return (
                  <Button
                    key={d.iso}
                    compact
                    selected={chosen}
                    variant={chosen ? "tonal" : "secondary"}
                    disabled={selectedFormLocked}
                    onPress={() =>
                      setForm((value) => ({
                        ...value,
                        startDate: d.iso,
                        endDate: selected.mode === "date_range" ? (addDaysIso(d.iso, 1) || value.endDate) : value.endDate,
                      }))
                    }
                  >
                    {d.label}
                  </Button>
                );
              })}
            </ScrollView>
          <Field
            label={
              selected.mode === "date_range" ? "تاريخ الوصول" : "تاريخ الموعد"
            }
            placeholder="YYYY-MM-DD"
            value={form.startDate}
            onChangeText={(startDate) =>
              setForm((value) => ({ ...value, startDate }))
            }
            disabled={selectedFormLocked}
            autoCapitalize="none"
          />
          {selected.mode === "date_range" ? (
            <Field
              label="تاريخ المغادرة"
              placeholder="YYYY-MM-DD"
              value={form.endDate}
              onChangeText={(endDate) =>
                setForm((value) => ({ ...value, endDate }))
              }
              disabled={selectedFormLocked}
              autoCapitalize="none"
            />
          ) : (
            <Field
              label={`وقت الموعد بتوقيت ${selected.city}`}
              placeholder="HH:MM"
              value={form.time}
              onChangeText={(time) => setForm((value) => ({ ...value, time }))}
              disabled={selectedFormLocked}
              keyboardType="numbers-and-punctuation"
              autoCapitalize="none"
            />
          )}
          </Stack>
          <Stack gap="sm" padding="sm" background="surface" radius="control" borderWidth={1} borderColor="border">
            <Row alignItems="center" gap="xs">
              <Badge tone="accent">{selected.packages && selected.packages.length > 0 ? "3" : "2"}</Badge>
              <Body emphasis="strong">بيانات الحضور والتواصل</Body>
            </Row>
          <Field
            label={
              selected.mode === "date_range"
                ? "عدد الوحدات"
                : "عدد الأشخاص أو الوحدات"
            }
            value={form.quantity}
            onChangeText={(quantity) =>
              setForm((value) => ({ ...value, quantity }))
            }
            disabled={selectedFormLocked}
            keyboardType="number-pad"
          />
          <Field
            label="اسم صاحب الطلب"
            value={form.contactName}
            onChangeText={(contactName) =>
              setForm((value) => ({ ...value, contactName }))
            }
            disabled={selectedFormLocked}
            autoComplete="name"
          />
          <Field
            label="رقم الهاتف مع مفتاح الدولة"
            value={form.phone}
            onChangeText={(phone) => setForm((value) => ({ ...value, phone }))}
            disabled={selectedFormLocked}
            keyboardType="phone-pad"
            autoComplete="tel"
          />
          <Card padding="md" gap="sm">
            <Body>
              سيظهر رقم هاتفك للتاجر ليتابع طلب الحجز. لا يوجد دفع عند الإرسال.
            </Body>
            <Consent
              checked={form.consent}
              disabled={selectedFormLocked}
              onPress={() =>
                setForm((value) => ({ ...value, consent: !value.consent }))
              }
            />
          </Card>
          </Stack>
          <Stack gap="sm" padding="sm" background="tint" radius="control" borderWidth={1} borderColor="border">
            <Row alignItems="center" justifyContent="space-between" gap="sm">
              <Row alignItems="center" gap="xs">
                <Badge tone="accent">{selected.packages && selected.packages.length > 0 ? "4" : "3"}</Badge>
                <Body emphasis="strong">التأكيد</Body>
              </Row>
              {(() => {
                const chosenPkg = selected.packages?.find((p) => p.id === (selectedPackageId ?? selected.packages?.[0]?.id));
                const estimate = estimateReservationTotal(selected, form, chosenPkg?.priceMinor);
                return (
                  <ItemTitle>
                    {estimate !== null
                      ? formatMoney(estimate, selected.currency)
                      : formatMoney(chosenPkg?.priceMinor ?? selected.unitPriceMinor, selected.currency)}
                  </ItemTitle>
                );
              })()}
            </Row>
            <Button
              variant="primary"
              disabled={busy}
              onPress={() => void submitRequest()}
            >
              {busy
                ? "جارٍ إرسال الطلب…"
                : pendingCommand.current
                  ? "إعادة المحاولة الآمنة"
                  : "إرسال طلب الحجز"}
            </Button>
          </Stack>
          </> : null}
          <Button
            compact
            variant="secondary"
            disabled={busy || pendingCommand.current !== null}
            onPress={() => {
              setSelected(null);
              setDetailTab("book");
              setError("");
              pendingCommand.current = null;
              setOfferOpened(false);
            }}
          >
            العودة إلى العروض
          </Button>
        </Card>
      ) : !bookingsView ? (
        <Stack gap="md">
          <>
          <Stack gap="xs">
            {appliedSearch || categoryId !== null ? (
              <Row gap="xs" alignItems="center" justifyContent="space-between">
                <Body size="caption" color="muted" role="status">
                  {categoryId !== null ? `${categories?.find((row) => row.id === categoryId)?.nameAr ?? "تصنيف"}` : ""}
                  {appliedSearch ? `${categoryId !== null ? " · " : ""}${appliedSearch}` : ""}
                </Body>
                <Button compact variant="secondary" disabled={offers === null} onPress={() => { setOfferSearch(""); void applyOfferFilter(null, ""); }}>مسح</Button>
              </Row>
            ) : null}
            {categories && !categoryError ? <>
              <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingVertical: 2 }}>
                <Button
                  compact
                  selected={allCategoriesOpen}
                  variant={allCategoriesOpen ? "tonal" : "secondary"}
                  onPress={() => setAllCategoriesOpen(true)}
                >
                  <Row alignItems="center" gap="xs">
                    <Feather name="grid" size={14} color={allCategoriesOpen ? theme.accent : theme.text} accessible={false} />
                    <Body color={allCategoriesOpen ? "accent" : "text"} size="caption" emphasis="strong">
                      كل التصنيفات
                    </Body>
                  </Row>
                </Button>
                {categories.filter((row) => row.destination === "reservations" && row.parentId === null && row.active).map((row) => (
                  <Button
                    key={row.id}
                    compact
                    selected={activeParentId === row.id}
                    variant={activeParentId === row.id ? "tonal" : "secondary"}
                    onPress={() => void applyOfferFilter(categoryId === row.id ? null : row.id, appliedSearch)}
                  >
                    <Row alignItems="center" gap="xs">
                      <Feather
                        name={reservationCategoryIcon(row.nameAr)}
                        size={14}
                        color={activeParentId === row.id ? theme.accent : theme.text}
                        accessible={false}
                      />
                      <Body color={activeParentId === row.id ? "accent" : "text"} size="caption" emphasis="strong">
                        {row.nameAr}
                      </Body>
                    </Row>
                  </Button>
                ))}
              </ScrollView>
              {activeParentId !== null && categories.some((row) => row.parentId === activeParentId && row.active) ? (
                <Row gap="xs" flexWrap="wrap">
                  {categories.filter((row) => row.parentId === activeParentId && row.active).map((row) => (
                    <Button key={row.id} compact variant={categoryId === row.id ? "primary" : "secondary"} selected={categoryId === row.id} onPress={() => void applyOfferFilter(categoryId === row.id ? activeParentId : row.id, appliedSearch)}>{row.nameAr}</Button>
                  ))}
                </Row>
              ) : null}
            </> : categoryError ? <Body color="muted">تعذر تحميل التصنيفات. يمكنك متابعة البحث في جميع العروض.</Body> : null}
          </Stack>
          {offers && offers.length > 0 && categoryId === null && !appliedSearch ? (() => {
            const dealCount = offers.filter((o) => o.hasDiscount).length;
            return (
              <Pressable
                accessibilityRole="button"
                accessibilityState={{ selected: dealsOnly }}
                onPress={() => setDealsOnly((v) => !v)}
              >
                <Row
                  alignItems="center"
                  justifyContent="space-between"
                  gap="sm"
                  padding="md"
                  background="tint"
                  radius="card"
                  borderWidth={dealsOnly ? 2 : 1}
                  borderColor={dealsOnly ? "accent" : "border"}
                >
                  <Row alignItems="center" gap="sm" flex={1}>
                    <Feather name="star" size={20} color={theme.accent} accessible={false} />
                    <Stack gap="xxs" flex={1}>
                      <Body emphasis="strong">
                        {dealsOnly ? "عرض العروض والتخفيضات فقط ✓" : "العروض والتخفيضات"}
                      </Body>
                      <Body size="caption" color="muted">
                        {dealCount > 0
                          ? `${dealCount} منشأة بعروض وتخفيضات لفترة محدودة · اضغط للتصفية`
                          : `${offers.length} عروض جاهزة لطلب الحجز`}
                      </Body>
                    </Stack>
                  </Row>
                  <Badge tone="accent">{String(dealCount > 0 ? dealCount : offers.length)}</Badge>
                </Row>
              </Pressable>
            );
          })() : null}
          {offers === null ? (
            <Body color="muted" role="status">جارٍ تحميل العروض…</Body>
          ) : (() => {
            const visibleOffers = dealsOnly ? offers.filter((o) => o.hasDiscount) : offers;
            if (visibleOffers.length === 0) return (
            <EmptyState
              title={dealsOnly ? "لا توجد تخفيضات حالية" : categoryId !== null || appliedSearch ? "لا توجد عروض مطابقة" : "لا توجد عروض منشورة حاليًا"}
              description={dealsOnly ? "اضغط على بطاقة العروض والتخفيضات لإظهار جميع العروض." : categoryId !== null || appliedSearch ? "جرّب فئة أخرى أو امسح البحث لعرض جميع العروض." : "تحقق لاحقًا من العروض المتاحة في مدينتك."}
            />
            );
            return (
            <Stack gap="sm">
              {Array.from({ length: Math.ceil(visibleOffers.length / offerColumns) }, (_, rowIndex) => (
                <Row key={`offer-row-${rowIndex}`} gap="sm" alignItems="stretch">
                  {visibleOffers.slice(rowIndex * offerColumns, rowIndex * offerColumns + offerColumns).map((offer) => {
                    const palette = reservationCategoryPalette(offer.categoryName);
                    return (
                    <Stack key={offer.id} flex={1}>
                      <Card
                        testID={`customer-reservation-offer-${offer.id}`}
                        padding="sm"
                        gap="xs"
                        flex={1}
                      >
                        <View
                          style={{
                            borderRadius: radii.control,
                            overflow: "hidden",
                            backgroundColor: palette.bg,
                            height: 112,
                            alignItems: "center",
                            justifyContent: "center",
                            gap: 6,
                          }}
                        >
                          {offer.coverImageUrl ? (
                            <ExpoImage
                              source={{ uri: offer.coverImageUrl }}
                              accessibilityLabel={offer.title}
                              contentFit="cover"
                              style={{ width: "100%", height: "100%" }}
                            />
                          ) : (
                            <>
                              <Feather name={reservationCategoryIcon(offer.categoryName)} size={32} color={palette.fg} accessible={false} />
                              <Text style={{ color: palette.fg, fontSize: 13, fontWeight: "700" }}>
                                {offer.categoryName}
                              </Text>
                            </>
                          )}
                          <View style={{ position: "absolute", top: 8, right: 8 }}>
                            <Badge tone="accent">
                              {offer.mode === "date_range" ? "إقامة" : "موعد"}
                            </Badge>
                          </View>
                          {offer.hasDiscount && offer.maxDiscountPercent ? (
                            <View style={{ position: "absolute", top: 8, left: 8 }}>
                              <Badge tone="success">{`عرض ${offer.maxDiscountPercent}%`}</Badge>
                            </View>
                          ) : null}
                        </View>
                        <ItemTitle>{offer.title}</ItemTitle>
                        <Body size="caption" color="muted">
                          {offer.storeName} · {offer.city}
                        </Body>
                        {offer.amenities && offer.amenities.length > 0 ? (
                          <Body size="caption" color="muted">
                            {offer.amenities.slice(0, 3).join(" · ")}
                          </Body>
                        ) : null}
                        <Body emphasis="strong" color="accent">{offerPriceRange(offer)}</Body>
                        <Stack flex={1} />
                        <Button
                          compact
                          variant="secondary"
                          disabled={loadingOffer !== null}
                          onPress={() => {
                            setSelectedPackageId(null);
                            setShowAllPackages(false);
                            void openOffer(offer);
                          }}
                        >
                          {loadingOffer === offer.id
                            ? "جارٍ الفتح…"
                            : "التفاصيل والحجز"}
                        </Button>
                      </Card>
                    </Stack>
                    );
                  })}
                  {visibleOffers.slice(rowIndex * offerColumns, rowIndex * offerColumns + offerColumns).length < offerColumns
                    ? Array.from({ length: offerColumns - visibleOffers.slice(rowIndex * offerColumns, rowIndex * offerColumns + offerColumns).length }, (_, pad) => (
                        <Stack key={`pad-${rowIndex}-${pad}`} flex={1} />
                      ))
                    : null}
                </Row>
              ))}
            </Stack>
            );
          })()}
          {!selected&&!openingBannerOffer?<DiscoveryReelsRail compact api={client} targetTypes={reservationReelTargets}
            onOpenStore={(storeId,offerId)=>offerId?void openReservationBannerOffer(storeId,offerId):router.replace({pathname:'/',params:{reservations:'1'}})}
            onOpenReservationOffer={(storeId,offerId)=>void openReservationBannerOffer(storeId,offerId)}/>:null}
          {!selected&&!openingBannerOffer&&banners.length>1?<DiscoveryBannerRail banners={banners.slice(1)} imageUri={(id,digest)=>client.publicBannerImageUri(id,digest,'reservations')}
            onOpen={banner=>{
              if(banner.destination.kind==='reservation_offer'&&banner.destination.offerId&&banner.destination.storeId){
                void openReservationBannerOffer(banner.destination.storeId,banner.destination.offerId);
              }
            }}/>:null}
          {offerNextAfter > 0 ? <Button variant="secondary" disabled={offerLoadingMore || offers === null} onPress={() => void loadMoreOffers()}>{offerLoadingMore ? "جارٍ تحميل المزيد…" : "عرض مزيد من العروض"}</Button> : null}
          {offers !== null && offers.length === 0 ? (
            <Button compact variant="secondary" disabled={busy} onPress={() => void refresh()}>تحديث العروض</Button>
          ) : null}
          </>
          {allCategoriesOpen && categories ? (
            <Modal visible transparent animationType="fade" onRequestClose={() => setAllCategoriesOpen(false)}>
              <View style={{ flex: 1, justifyContent: "center", padding: spacing.lg, backgroundColor: theme.overlay }}>
                <Card padding="lg" gap="md">
                  <Row alignItems="center" justifyContent="space-between" gap="sm">
                    <SectionTitle>كل تصنيفات الحجوزات</SectionTitle>
                    <Button compact variant="secondary" onPress={() => setAllCategoriesOpen(false)}>إغلاق</Button>
                  </Row>
                  <ScrollView style={{ maxHeight: 360 }}>
                    <Row gap="xs" flexWrap="wrap">
                      <Button compact variant={categoryId === null ? "tonal" : "secondary"} onPress={() => { setAllCategoriesOpen(false); void applyOfferFilter(null, appliedSearch); }}>
                        كل العروض
                      </Button>
                      {categories.filter((row) => row.destination === "reservations" && row.active).map((row) => (
                        <Button
                          key={row.id}
                          compact
                          selected={categoryId === row.id}
                          variant={categoryId === row.id ? "tonal" : "secondary"}
                          onPress={() => { setAllCategoriesOpen(false); void applyOfferFilter(row.id, appliedSearch); }}
                        >
                          <Row alignItems="center" gap="xs">
                            <Feather name={reservationCategoryIcon(row.nameAr)} size={14} color={categoryId === row.id ? theme.accent : theme.text} accessible={false} />
                            <Body color={categoryId === row.id ? "accent" : "text"} size="caption" emphasis="strong">{row.nameAr}</Body>
                          </Row>
                        </Button>
                      ))}
                    </Row>
                  </ScrollView>
                </Card>
              </View>
            </Modal>
          ) : null}
        </Stack>
      ) : null}
      {!selected && bookingsView ? (session ? (
        <Stack gap="md">
          <SectionTitle>حجوزاتي</SectionTitle>
          {orderedReservations === null ? (
            reservationsReadFailed ? null : (
              <Body color="muted">جارٍ تحميل حجوزاتك…</Body>
            )
          ) : orderedReservations.length === 0 ? (
            <Body color="muted">لا توجد لديك حجوزات بعد.</Body>
          ) : (
            orderedReservations.map((reservation) => (
              <Card
                key={reservation.id}
                testID={`customer-reservation-${reservation.id}`}
                padding="md"
                gap="sm"
              >
                <Row
                  alignItems="center"
                  justifyContent="space-between"
                  gap="sm"
                >
                  <Stack gap="xxs" flex={1}>
                    <ItemTitle>
                      {reservation.offerTitle} · {reservation.storeName}
                    </ItemTitle>
                    <Body color="muted">
                      {reservation.mode === "date_range" ? "إقامة" : "موعد"} ·{" "}
                      {formatRange(
                        reservation.startsAtUtc,
                        reservation.endsAtUtc,
                        reservation.storeTimeZone,
                        reservation.mode === "date_range",
                      )}
                    </Body>
                  </Stack>
                  <Badge
                    tone={
                      reservation.state === "confirmed"
                        ? "success"
                        : reservation.state === "requested"
                          ? "warning"
                          : "neutral"
                    }
                  >
                    {reservationStatus(reservation.state)}
                  </Badge>
                </Row>
                <Body>
                  {formatMoney(reservation.totalMinor, reservation.currency)} ·{" "}
                  {reservation.quantity}{" "}
                  {reservation.quantity === 1 ? "وحدة" : "وحدات"}
                </Body>
                {reservation.state === "requested" ||
                reservation.state === "confirmed" ? (
                  cancelId === reservation.id ? (
                    <Row gap="sm">
                      <Button
                        variant="danger"
                        disabled={busy}
                        onPress={() =>
                          void cancelReservation(
                            reservation.id,
                            reservation.revision,
                          )
                        }
                      >
                        تأكيد الإلغاء
                      </Button>
                      <Button
                        variant="secondary"
                        disabled={busy}
                        onPress={() => setCancelId(null)}
                      >
                        رجوع
                      </Button>
                    </Row>
                  ) : (
                    <Button
                      variant="secondary"
                      disabled={busy}
                      onPress={() => setCancelId(reservation.id)}
                    >
                      إلغاء{" "}
                      {reservation.state === "requested" ? "الطلب" : "الحجز"}
                    </Button>
                  )
                ) : null}
              </Card>
            ))
          )}
          {nextAfter > loadedOffset ? (
            <Button
              variant="secondary"
              disabled={busy || loadingMore}
              onPress={() => void loadMoreReservations()}
            >
              {loadingMore ? "جارٍ التحميل…" : "عرض المزيد من الحجوزات"}
            </Button>
          ) : null}
        </Stack>
      ) : (
        <Banner tone="info">
          <Body>
            يمكنك استعراض العروض دون تسجيل الدخول. يلزم تسجيل الدخول قبل إرسال
            طلب الحجز.
          </Body>
          <Button
            variant="secondary"
            onPress={() =>
              router.push({ pathname: "/", params: { account: "1" } })
            }
          >
            فتح الحساب
          </Button>
        </Banner>
      )) : null}

    </Stack>
  );
}

function Consent({
  checked,
  disabled,
  onPress,
}: {
  checked: boolean;
  disabled: boolean;
  onPress: () => void;
}) {
  return (
    <Pressable
      accessibilityRole="checkbox"
      accessibilityState={{ checked, disabled }}
      aria-checked={checked}
      disabled={disabled}
      onPress={onPress}
      style={({ pressed }) => ({
        minHeight: 44,
        justifyContent: "center",
        borderRadius: 8,
        opacity: disabled ? 0.55 : pressed ? 0.75 : 1,
      })}
    >
      <Row alignItems="center" gap="sm">
        <Body color={checked ? "accent" : "muted"}>{checked ? "☑" : "☐"}</Body>
        <Body>أوافق على مشاركة رقم هاتفي مع التاجر بخصوص هذا الطلب.</Body>
      </Row>
    </Pressable>
  );
}
