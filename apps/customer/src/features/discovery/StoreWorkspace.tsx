import {
  type ActiveServiceArea,
  type CustomerAddress,
  formatMoney,
  type MerchandisingBanner,
  type Offer,
  type PublishedStore,
  type ReviewedCheckout,
  ServiceError,
  type Session,
} from "@bthwani/api-client";
import {
  Body,
  Button,
  ItemTitle,
  Loading,
  Row,
  Stack,
} from "@bthwani/ui/components";
import { useProductDateTime } from "@bthwani/ui/date-time";
import type { Client, Commit } from "@bthwani/ui/delivery-board";
import { uuid } from "expo";
import { router, useGlobalSearchParams } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";
import { applyBudgetPlan } from "../cart/budget-plan";
import {
  addBundleToCart,
  changeDiscoveryOffer,
  type Cart,
  draftQuantity,
  editLine,
  removeLine,
  reviewCart,
  reviewLine,
  visibleDrafts,
} from "../cart/cart";
import { SavedShoppingLists } from "../cart/SavedShoppingLists";
import { SharedShoppingList } from "../cart/SharedShoppingList";
import { ShoppingListShare } from "../cart/ShoppingListShare";
import { addSharedList } from "../cart/shared-list-cart";
import type { CartDraftBook } from "../cart/useCartDraftBook";
import { BasketReminderReview } from "../checkout/BasketReminderReview";
import { BasketReview } from "../checkout/BasketReview";
import type { BasketReviewFlow } from "../checkout/basket-review-flow";
import { closeAndReadCheckout } from "../checkout/close-checkout";
import { measuredCheckoutBody } from "../checkout/measured-checkout";
import { useStorePolicyReview } from "../checkout/StorePolicyReview";
import { useStoreCheckout } from "../checkout/useStoreCheckout";
import {
  type BrowsingLocation,
  serviceCities,
} from "../home/browsing-location";
import type { CustomerPage } from "../home/CustomerNavigation";
import { openOrderReceipt } from "../orders/CustomerOrderReceipt";
import { CustomerOrderTabs } from "../orders/CustomerOrderTabs";
import { StoreMetadata } from "../stores/metadata/StoreMetadata";
import { RecoveryPickup } from "../stores/RecoveryPickup";
import { StoreExperience } from "../stores/StoreExperience";
import { StoreRatingSummary } from "../stores/StoreRating";
import {
  PublicCampaignBrowser,
  useFeaturedCampaigns,
} from "./content/MarketingCampaigns";
import { PublicBannerBrowser } from "./content/PublicBannerBrowser";
import { usePublicContentPage } from "./content/usePublicContentFeed";
import { FavoriteOffers } from "./favorites/FavoriteOffers";
import { FavoriteButton, FavoriteStores } from "./favorites/FavoriteStores";
import { useDiscoveryFavoriteIds } from "./favorites/useDiscoveryFavoriteIds";
import {
  distanceLabel,
  type NearbyOrigin,
  straightLineKm,
} from "./locations/nearby-stores";
import { useDiscoveryProductSearch } from "./products/DiscoveryProductSearch";
import { StoreOfferFollowControl } from "./StoreOfferFollowControl";
import { StoreDiscoveryResults } from "./stores/StoreDiscoveryResults";
import {
  acceptsOrders,
  type StoreFilters,
  type StoreOrder,
  searchPublishedStores,
} from "./stores/store-search";
import { usePublishedStoreRefresh } from "./stores/usePublishedStoreRefresh";

type Props = {
  searchMode?: boolean;
  browsingLocation: BrowsingLocation | null;
  onBrowsingLocation: (location: BrowsingLocation | null) => void;
  page: CustomerPage;
  session: Session | undefined;
  api: Client;
  scope: string | undefined;
  busy: boolean;
  commit: Commit;
  pending: ReviewedCheckout[];
  journey: Awaited<ReturnType<Client["checkoutJourney"]>>;
  journeyHistory: Awaited<ReturnType<Client["checkoutJourneyHistory"]>>;
  owner: string | undefined;
  canEditDraft: boolean;
  canCheckout: boolean;
  onRetryCheckoutRead: () => void;
  draftBook: CartDraftBook;
  savedAddresses: CustomerAddress[];
};
type StoreDetail = {
  store: PublishedStore;
  offers: Offer[];
  complete: boolean;
};
type StoreRead = {
  api: Client;
  shop: string | undefined;
  refresh: number;
  data: PublishedStore[] | StoreDetail | null | "not-found";
};
type ServiceAreasRead = {
  api: Client;
  refresh: number;
  status: "loading" | "ready" | "error";
  items: ActiveServiceArea[];
};

export function StoreWorkspace({
  searchMode = false,
  page,
  api,
  session,
  scope,
  busy,
  commit,
  pending,
  journey,
  journeyHistory,
  owner,
  canEditDraft,
  canCheckout,
  onRetryCheckoutRead,
  draftBook,
  savedAddresses,
  browsingLocation,
  onBrowsingLocation,
}: Props) {
  const formatDate = useProductDateTime();
  const {
    id,
    item: sharedItem,
    campaign: sharedCampaign,
    cart: cartPage,
    pickup: pickupPage,
    browse,
    favorites,
    location,
    campaigns: campaignPage,
    campaignCursor,
    bannerOffers,
    bannerCursor,
    from,
    gtin,
    measuredItem,
    inquiry: openInquiry,
    sharedList,
    savedLists,
    quantity: requestedQuantity,
  } = useGlobalSearchParams<{
    id?: string;
    item?: string;
    campaign?: string;
    cart?: string;
    pickup?: string;
    browse?: string;
    favorites?: string;
    location?: string;
    campaigns?: string;
    campaignCursor?: string;
    bannerOffers?: string;
    bannerCursor?: string;
    from?: string;
    gtin?: string;
    measuredItem?: string;
    inquiry?: string;
    sharedList?: string;
    savedLists?: string;
    quantity?: string;
  }>();
  const shop = id;
  // Retain the reviewed publication across checkout attempt and account refreshes.
  const policyStoreId = shop && /^[1-9][0-9]*$/.test(shop) ? Number(shop) : 0;
  const policies = useStorePolicyReview(api, policyStoreId, owner, busy);
  const sharedId =
    typeof sharedItem === "string" &&
    /^[1-9][0-9]*$/.test(sharedItem) &&
    Number.isSafeInteger(Number(sharedItem))
      ? Number(sharedItem)
      : undefined;
  const measuredId =
    typeof measuredItem === "string" &&
    /^[1-9][0-9]*$/.test(measuredItem) &&
    Number.isSafeInteger(Number(measuredItem))
      ? Number(measuredItem)
      : undefined;
  const sharedCampaignId =
    typeof sharedCampaign === "string" &&
    /^[1-9][0-9]*$/.test(sharedCampaign) &&
    Number.isSafeInteger(Number(sharedCampaign))
      ? Number(sharedCampaign)
      : undefined;
  const cursor =
    campaignCursor &&
    /^[1-9]\d*$/.test(campaignCursor) &&
    Number.isSafeInteger(Number(campaignCursor))
      ? Number(campaignCursor)
      : undefined;
  const bannerPageCursor =
    bannerCursor &&
    /^[1-9]\d*$/.test(bannerCursor) &&
    Number.isSafeInteger(Number(bannerCursor))
      ? Number(bannerCursor)
      : undefined;
  const [read, setRead] = useState<StoreRead>();
  const [serviceAreasRead, setServiceAreasRead] = useState<ServiceAreasRead>();
  const [serviceAreasRefresh, setServiceAreasRefresh] = useState(0);
  const [query, setQuery] = useState("");
  const [productSearchOpen, setProductSearchOpen] = useState(false);
  const productSearch = useDiscoveryProductSearch(api);
  const [openedProduct, setOpenedProduct] = useState<{
    storeId: number;
    itemId: number;
  }>();
  const [otherFilters, setFilters] = useState<StoreFilters>({});
  const [favoriteScope, setFavoriteScope] = useState<string>();
  const favoriteOnly = !!scope && !!session && favoriteScope === scope;
  const favoriteStores = useDiscoveryFavoriteIds(
    api,
    session,
    scope,
    favoriteOnly && shop === undefined,
  );
  // A selection belongs to the account that made it.
  useEffect(() => {
    setFavoriteScope((value) => (value === scope ? value : undefined));
  }, [scope]);
  const filters: StoreFilters = {
    ...otherFilters,
    serviceAreaId: browsingLocation?.area?.serviceAreaId,
    cityId: browsingLocation?.city?.cityId,
  };
  const [openedDiscoveryStore, setOpenedDiscoveryStore] = useState<number>();
  const [storeOrder, setStoreOrder] = useState<StoreOrder>("original");
  const [nearby, setNearby] = useState<NearbyOrigin | null>(null);
  const [nearbyRevision, setNearbyRevision] = useState(0);
  const visibleNearby = nearby && nearby.scope === scope ? nearby : null;
  const visibleOrder =
    storeOrder === "nearby" && !visibleNearby ? "original" : storeOrder;
  useEffect(() => {
    setNearby((current) => (current?.scope === scope ? current : null));
    setStoreOrder((current) =>
      current === "nearby" && nearby?.scope !== scope ? "original" : current,
    );
  }, [scope, nearby]);
  const storePageKey = JSON.stringify([
    query,
    filters,
    visibleOrder,
    favoriteOnly,
    nearbyRevision,
  ]);
  const selectNearby = useCallback(
    (origin: NearbyOrigin | null) => {
      if (origin && origin.scope !== scope) return;
      setNearby(origin);
      setNearbyRevision((n) => n + 1);
      setStoreOrder((current) =>
        origin ? "nearby" : current === "nearby" ? "original" : current,
      );
    },
    [scope],
  );
  const [storePage, setStorePage] = useState({ key: storePageKey, page: 0 });
  useEffect(() => setStorePage({ key: storePageKey, page: 0 }), [storePageKey]);
  const [refresh, setRefresh] = useState(0);
  const readBanners = useCallback(
    async () => ({
      items:
        shop === undefined && sharedList === undefined && savedLists !== "1"
          ? await api.publishedBanners("discovery")
          : ([] as MerchandisingBanner[]),
    }),
    [api, shop, sharedList, savedLists],
  );
  const bannerFeed = usePublicContentPage(readBanners, refresh);
  const banners = bannerFeed.state === "ready" ? bannerFeed.page.items : [];
  const readOfferBanners = useCallback(async()=>({
    items:shop===undefined&&sharedList===undefined&&savedLists!=="1"
      ?await api.publishedBanners("discovery_offers"):[] as MerchandisingBanner[],
  }),[api,shop,sharedList,savedLists]);
  const offerFeed=usePublicContentPage(readOfferBanners,refresh);
  const offerBanners=offerFeed.state==="ready"?offerFeed.page.items:[];
  const campaigns = useFeaturedCampaigns(api, refresh, savedLists !== "1");
  const [discard, setDiscard] = useState<{
    owner: string | undefined;
    id: number;
  }>();
  const [reviewFlow, setReviewFlow] = useState<BasketReviewFlow>();
  const [historyView, setHistoryView] = useState<{
    scope: string | undefined;
    open: boolean;
    count: number;
  }>({ scope, open: false, count: 5 });
  const historyOpen = historyView.scope === scope && historyView.open;
  const historyCount = historyView.scope === scope ? historyView.count : 5;
  const [olderHistoryState, setOlderHistoryState] = useState<{
    owner: string | undefined;
    cursor?: string;
    exhausted?: boolean;
    items: Props["journeyHistory"];
  }>({ owner, items: [] });
  const historyCursor = journeyHistory.at(-1)?.journeyId;
  const olderPage =
    scope &&
    olderHistoryState.owner === scope &&
    olderHistoryState.cursor === historyCursor
      ? olderHistoryState
      : undefined;
  const olderHistory = olderPage?.items ?? [];
  const previousJourneys = [...journeyHistory, ...olderHistory].filter(
    (item) => item.journeyId !== journey?.journeyId,
  );
  const scopedRead =
    read?.shop === shop && read?.api === api ? read : undefined;
  const data = scopedRead?.refresh === refresh ? scopedRead.data : undefined;
  const acceptStore = useCallback(
    (store: PublishedStore) => {
      setRead((value) => {
        if (
          value?.api !== api ||
          value.shop !== shop ||
          value.refresh !== refresh ||
          !value.data ||
          typeof value.data !== "object" ||
          Array.isArray(value.data) ||
          value.data.store.id !== store.id
        )
          return value;
        return { ...value, data: { ...value.data, store } };
      });
    },
    [api, shop, refresh],
  );
  const failStore = useCallback(
    (notFound: boolean) => {
      setRead((value) =>
        value?.api === api && value.shop === shop && value.refresh === refresh
          ? { ...value, data: notFound ? "not-found" : null }
          : value,
      );
    },
    [api, shop, refresh],
  );
  const checkingStore = usePublishedStoreRefresh(
    api,
    shop,
    refresh,
    !!data && typeof data === "object" && !Array.isArray(data),
    acceptStore,
    failStore,
  );
  // Keep the same Store mounted during its refresh so the draft isn't reset.
  // This snapshot can never authorize checkout and is discarded on failure.
  const displayed = data === undefined ? scopedRead?.data : data;
  const stores = Array.isArray(displayed) ? displayed : undefined;
  const detail =
    displayed && typeof displayed === "object" && !Array.isArray(displayed)
      ? displayed
      : undefined;
  const storeDistance =
    visibleNearby && detail?.store.discoveryLocation
      ? distanceLabel(
          straightLineKm(visibleNearby.point, detail.store.discoveryLocation),
        )
      : undefined;
  const unavailable = data === "not-found";
  const error = data === null || unavailable;
  const { drafts, memoryOnly, reminderStorageBlocked, sync, edit, editMany } =
    draftBook;
  const draftReady = canEditDraft && drafts.owner === owner;
  const storesForScope = visibleDrafts(drafts, owner, draftReady);
  const storeId = detail?.store.id;
  const cart: Cart =
    storeId !== undefined && String(storeId) === shop
      ? (storesForScope[storeId] ?? {})
      : {};
  useEffect(() => sync(owner, canEditDraft), [owner, canEditDraft, sync]);
  useEffect(() => {
    setReviewFlow((value) => (value?.owner === owner ? value : undefined));
  }, [owner]);
  function updateCart(id: number, update: (current: Cart) => Cart) {
    return draftReady && edit(owner, id, update);
  }
  const {
    activeAttempts,
    confirmed,
    setMeasuredRecovery,
    retry,
    localOnly,
    confirmClose,
    setCloseConfirmation,
    recoveryBlocked,
    showRecovery,
    finishCheckout,
    reserve,
  } = useStoreCheckout({
    scope,
    owner,
    shop,
    page,
    canCheckout,
    pending,
    commit,
    reviewFlow,
    setReviewFlow,
    journey,
    previousJourneys,
    updateCart,
    onRefresh: () => setRefresh((n) => n + 1),
  });
  useEffect(() => {
    let active = true;
    setRead((current) =>
      current?.api === api && current.shop === shop ? current : undefined,
    );
    function show(data: StoreRead["data"]) {
      if (active) setRead({ api, shop, refresh, data });
    }
    async function load() {
      if (shop === undefined)
        return sharedList === undefined && savedLists !== "1"
          ? api.discoverStores()
          : [];
      if (typeof shop !== "string" || !/^[1-9][0-9]*$/.test(shop))
        throw new Error();
      const result = await api.shop(Number(shop), true);
      return { ...result, complete: result.offers.length < 24 };
    }
    void load().then(show, (error) =>
      show(
        error instanceof ServiceError &&
          error.status === 404 &&
          shop !== undefined
          ? "not-found"
          : null,
      ),
    );
    return () => {
      active = false;
    };
  }, [api, shop, refresh, sharedList, savedLists]);
  const areaAttempt = refresh + serviceAreasRefresh;
  useEffect(() => {
    if (shop !== undefined || sharedList !== undefined || savedLists === "1")
      return;
    let active = true;
    setServiceAreasRead((current) =>
      current?.api === api && current.refresh === areaAttempt
        ? current
        : { api, refresh: areaAttempt, status: "loading", items: [] },
    );
    void api.listActiveServiceAreas().then(
      (areas) => {
        if (active)
          setServiceAreasRead({
            api,
            refresh: areaAttempt,
            status: "ready",
            items: areas,
          });
      },
      () => {
        if (active)
          setServiceAreasRead({
            api,
            refresh: areaAttempt,
            status: "error",
            items: [],
          });
      },
    );
    return () => {
      active = false;
    };
  }, [api, shop, areaAttempt, sharedList, savedLists]);
  const scopedServiceAreas =
    serviceAreasRead?.api === api && serviceAreasRead.refresh === areaAttempt
      ? serviceAreasRead
      : undefined;
  const serviceAreas =
    scopedServiceAreas?.status === "ready" ? scopedServiceAreas.items : [];
  const serviceAreasState = scopedServiceAreas?.status ?? "loading";
  function changeFilters(next: StoreFilters) {
    setFilters({ ...next, serviceAreaId: undefined, cityId: undefined });
    if (next.serviceAreaId !== undefined) {
      if (next.serviceAreaId === browsingLocation?.area?.serviceAreaId) return;
      const area = serviceAreas.find(
        (item) => item.serviceAreaId === next.serviceAreaId,
      );
      if (area) onBrowsingLocation({ area });
      return;
    }
    if (next.cityId !== undefined) {
      if (next.cityId === browsingLocation?.city?.cityId) return;
      const city = serviceCities(serviceAreas).find(
        (item) => item.cityId === next.cityId,
      );
      if (city) onBrowsingLocation({ city });
      return;
    }
    if (browsingLocation) onBrowsingLocation(null);
  }
  function resumeJourney(selected: Props["journey"]) {
    if (!scope || !selected) return;
    showRecovery(null);
    setReviewFlow({
      owner: scope,
      journeyId: selected.journeyId,
      outcomes: selected.stores.flatMap((store) =>
        store.state === "recorded" && typeof store.orderId === "number"
          ? [{ storeId: store.storeId, orderId: store.orderId }]
          : [],
      ),
    });
  }
  // Opening the cart tab starts from the cart overview.
  useEffect(() => {
    if (cartPage === "1") setReviewFlow(undefined);
  }, [cartPage]);
  const receiptLink = confirmed ? (
    <Button
      variant="ghost"
      disabled={busy}
      onPress={() => openOrderReceipt(confirmed.id)}
    >
      عرض إيصال الطلب رقم {confirmed.id}
    </Button>
  ) : null;
  const [extra, setExtra] = useState<{
    api: Client;
    shop: string;
    refresh: number;
    offers: Offer[];
  }>();
  const extras =
    extra?.api === api && extra.shop === shop && extra.refresh === refresh
      ? extra.offers
      : [];
  const offers = [
    ...(detail?.offers ?? []),
    ...extras.filter(
      (item) => !detail?.offers.some((row) => row.id === item.id),
    ),
  ];
  const review = reviewCart(cart, offers);
  const allFlight = useRef<
    | { api: Client; shop: string; refresh: number; promise: Promise<boolean> }
    | undefined
  >(undefined);
  const requestAll = useCallback(() => {
    if (!shop) return Promise.resolve(false);
    const current = allFlight.current;
    if (
      current?.api === api &&
      current.shop === shop &&
      current.refresh === refresh
    )
      return current.promise;
    const promise = api
      .shop(Number(shop))
      .then(
        (result) => {
          setRead((value) =>
            value?.api === api &&
            value.shop === shop &&
            value.refresh === refresh
              ? { ...value, data: { ...result, complete: true } }
              : value,
          );
          return true;
        },
        () => false,
      )
      .finally(() => {
        if (allFlight.current?.promise === promise)
          allFlight.current = undefined;
      });
    allFlight.current = { api, shop, refresh, promise };
    return promise;
  }, [api, shop, refresh]);
  const lookupKey =
    detail && !detail.complete
      ? Object.values(cart)
          .map((line) => line.itemId)
          .filter((id) => !detail.offers.some((item) => item.id === id))
          .sort((a, b) => a - b)
          .join(",")
      : "";
  const [lookupAttempt, setLookupAttempt] = useState(0);
  const [lookup, setLookup] = useState<{
    api: Client;
    shop: string;
    refresh: number;
    key: string;
    attempt: number;
    ok: boolean;
  }>();
  const lookupResult =
    lookup?.api === api &&
    lookup.shop === shop &&
    lookup.refresh === refresh &&
    lookup.key === lookupKey &&
    lookup.attempt === lookupAttempt
      ? lookup
      : undefined;
  const missingCart = !!lookupKey && !lookupResult?.ok;
  const failedLookup = !!lookupResult && !lookupResult.ok;
  useEffect(() => {
    if (!shop || !lookupKey) return;
    let active = true;
    setLookup(undefined);
    const ids = lookupKey.split(",").map(Number);
    const batches = Array.from({ length: Math.ceil(ids.length / 50) }, (_, i) =>
      ids.slice(i * 50, i * 50 + 50),
    );
    void Promise.all(
      batches.map((batch) => api.catalogueLookup(Number(shop), batch)),
    ).then(
      (groups) => {
        if (!active) return;
        const wanted = new Set(ids),
          rows = groups.flat();
        setExtra((previous) => {
          const old =
            previous?.api === api &&
            previous.shop === shop &&
            previous.refresh === refresh
              ? previous.offers
              : [];
          return {
            api,
            shop,
            refresh,
            offers: [...old.filter((item) => !wanted.has(item.id)), ...rows],
          };
        });
        setLookup({
          api,
          shop,
          refresh,
          key: lookupKey,
          attempt: lookupAttempt,
          ok: true,
        });
      },
      () => {
        if (active)
          setLookup({
            api,
            shop,
            refresh,
            key: lookupKey,
            attempt: lookupAttempt,
            ok: false,
          });
      },
    );
    return () => {
      active = false;
    };
  }, [api, shop, refresh, lookupKey, lookupAttempt]);
  function remember(item: Offer) {
    if (!shop || item.storeId !== Number(shop)) return;
    setRead((value) => {
      if (
        value?.api !== api ||
        value.shop !== shop ||
        value.refresh !== refresh ||
        !value.data ||
        typeof value.data !== "object" ||
        Array.isArray(value.data)
      )
        return value;
      return {
        ...value,
        data: {
          ...value.data,
          offers: value.data.offers.map((row) =>
            row.id === item.id ? item : row,
          ),
        },
      };
    });
    setExtra((previous) => {
      const rows =
        previous?.api === api &&
        previous.shop === shop &&
        previous.refresh === refresh
          ? previous.offers
          : [];
      return {
        api,
        shop,
        refresh,
        offers: [...rows.filter((row) => row.id !== item.id), item],
      };
    });
  }
  async function nextCataloguePage() {
    if (!shop || !detail || detail.complete) return false;
    const after = detail.offers.at(-1)?.id ?? 0;
    try {
      const rows = await api.cataloguePage(Number(shop), after);
      setRead((value) => {
        if (
          value?.api !== api ||
          value.shop !== shop ||
          value.refresh !== refresh ||
          !value.data ||
          typeof value.data !== "object" ||
          Array.isArray(value.data) ||
          value.data.complete
        )
          return value;
        if (value.data.offers.at(-1)?.id !== after) return value;
        return {
          ...value,
          data: {
            ...value.data,
            offers: [...value.data.offers, ...rows],
            complete: rows.length < 24,
          },
        };
      });
      return true;
    } catch {
      return false;
    }
  }
  if (retry)
    return (
      <Stack gap="md" padding="lg" radius="card" background="surface">
        <ItemTitle>محاولة شراء محفوظة</ItemTitle>
        {receiptLink}
        <Body>
          المتجر رقم {retry.storeId}. سنستعلم عن النتيجة قبل إعادة الحجز.
        </Body>
        {localOnly ? (
          <Body color="warning" role="status">
            لم تظهر المحاولة في قائمة الخادم بعد. يمكنك إعادة تأكيد المراجعة
            بالمرجع نفسه.
          </Body>
        ) : null}
        {activeAttempts
          .filter((attempt) => attempt.requestId !== retry.requestId)
          .map((attempt) => (
            <Button
              key={attempt.requestId}
              disabled={busy}
              onPress={() => showRecovery(attempt.requestId)}
            >
              محاولة المتجر رقم {attempt.storeId}
            </Button>
          ))}
        <Button disabled={busy} onPress={() => showRecovery(null)}>
          متابعة التسوق في متاجر أخرى
        </Button>
        {journey ? (
          <Button disabled={busy} onPress={() => resumeJourney(journey)}>
            استعادة نتائج مراجعة السلال
          </Button>
        ) : null}
        {retry.items.map((i) => (
          <Stack key={i.itemId} gap="xs">
            <Body emphasis="strong">{i.expected.title}</Body>
            <Body>
              {i.measuredQuantity
                ? `${i.measuredQuantity.requestedBase} ${i.measuredQuantity.baseUnit}`
                : `${i.quantity} ${i.expected.unit}`}{" "}
              · {formatMoney(i.expected.priceMinor, i.expected.currency)}
            </Body>
            {i.preparationNote ? (
              <Body color="muted">
                ملاحظة تحضير الصنف · {i.preparationNote.text}
              </Body>
            ) : null}
          </Stack>
        ))}
        {retry.items[0] ? (
          <Body>
            الإجمالي{" "}
            {formatMoney(
              retry.items.reduce(
                (sum, i) =>
                  sum + BigInt(i.quantity) * BigInt(i.expected.priceMinor),
                0n,
              ),
              retry.items[0].expected.currency,
            )}
          </Body>
        ) : null}
        {retry.handoverMethod === "delivery" ? (
          <Body>
            جهة التوصيل:{" "}
            {retry.deliverySource === "bthwani"
              ? "كابتن بثواني"
              : "كابتن المتجر"}
          </Body>
        ) : null}
        {retry.handoverMethod === "delivery" &&
        stores?.some(
          (s) =>
            s.id === retry.storeId &&
            ((retry.deliverySource === "store" && !s.storeDeliveryEnabled) ||
              (retry.deliverySource === "bthwani" &&
                !s.platformDeliveryEnabled)),
        ) ? (
          <Body color="warning" role="alert">
            جهة التوصيل المختارة غير متاحة حاليًا في المتجر. يمكنك الاستعلام عن
            طلب سابق أو إنهاء المحاولة.
          </Body>
        ) : null}
        {retry.handoverMethod === "delivery" && retry.deliveryDestination ? (
          <Body>
            توصيل: {retry.deliveryDestination.recipientName} ·{" "}
            {retry.deliveryDestination.address}
          </Body>
        ) : retry.handoverMethod === "pickup" ? (
          <RecoveryPickup
            api={api}
            storeId={retry.storeId}
            selection={retry.pickupSelection}
            central={retry.centralPickup}
          />
        ) : null}
        {recoveryBlocked ? (
          <Body color="warning" role="alert">
            لا يمكن متابعة الحجز بهذه المراجعة. يمكنك إنهاء المحاولة ثم مراجعة
            طلب جديد.
          </Body>
        ) : (
          <Button
            variant="primary"
            disabled={busy}
            onPress={() => reserve(retry, !localOnly)}
          >
            متابعة الحجز السابق
          </Button>
        )}
        {confirmClose ? (
          <Stack gap="sm">
            <Body>
              إنهاء المحاولة يمنع إنشاء طلب جديد منها، ولا يلغي أي طلب مسجل.
            </Body>
            <Button
              disabled={busy}
              onPress={() =>
                commit(async (client, session) => {
                  const outcome = await closeAndReadCheckout(
                    async () => {
                      if (localOnly)
                        await client.saveCheckoutAttempt(session, retry);
                      try {
                        await client.closeCheckoutAttempt(
                          session,
                          retry.requestId,
                        );
                      } catch (error) {
                        if (error instanceof ServiceError && error.status < 500)
                          throw error;
                        // A lost reply may have closed the attempt. Check the owner's active attempts.
                        const attempts =
                          await client.listCheckoutAttempts(session);
                        if (
                          attempts.some(
                            (attempt) => attempt.requestId === retry.requestId,
                          )
                        )
                          throw error;
                      }
                    },
                    () => client.checkoutReceipt(session, retry),
                  );
                  if (!outcome.verified) {
                    setCloseConfirmation(undefined);
                    setRefresh((n) => n + 1);
                    router.replace("/");
                    return "أُنهِيت المحاولة، وتعذّر التحقق من الطلب. راجع طلباتك قبل شراء السلة مجددًا.";
                  }
                  if (outcome.receipt)
                    return finishCheckout(
                      client,
                      session,
                      retry,
                      outcome.receipt.id,
                      false,
                      true,
                    );
                  setMeasuredRecovery(undefined);
                  setCloseConfirmation(undefined);
                  setRefresh((n) => n + 1);
                  router.replace("/");
                  return "تم إنهاء المحاولة. راجع طلباتك.";
                }, "لم يتأكد إنهاء المحاولة. راجع الحالة المحدّثة.")
              }
            >
              تأكيد إنهاء المحاولة
            </Button>
            <Button
              disabled={busy}
              onPress={() => setCloseConfirmation(undefined)}
            >
              رجوع
            </Button>
          </Stack>
        ) : (
          <Button
            disabled={busy}
            onPress={() => {
              if (scope)
                setCloseConfirmation({ scope, requestId: retry.requestId });
            }}
          >
            إنهاء المحاولة السابقة
          </Button>
        )}
      </Stack>
    );
  function change(item: Offer, delta: number) {
    if (storeId === undefined) return;
    remember(item);
    updateCart(storeId, (prev) => {
      const current = prev[item.id];
      const qty = current ? draftQuantity(current) : 0;
      if (qty === null) return prev;
      const next = qty + delta;
      if (next < 0 || next > 10000) return prev;
      return editLine(prev, item, String(next));
    });
  }
  const foundStores = stores && searchPublishedStores(stores, query, filters);
  const matches =
    foundStores &&
    (favoriteOnly
      ? foundStores.filter((store) => favoriteStores.ids?.has(store.id))
      : foundStores);
  const loading = data === undefined;
  const unavailableId = unavailable ? Number(shop) : 0;
  const canDiscard =
    draftReady &&
    unavailableId > 0 &&
    Object.keys(storesForScope[unavailableId] ?? {}).length > 0;
  const confirmDiscard =
    discard?.id === unavailableId && discard.owner === owner;
  const currentReview =
    scope && draftReady && reviewFlow?.owner === scope ? reviewFlow : undefined;
  function openCanonicalStore(id: number) {
    setDiscard(undefined);
    router.replace({ pathname: "/store/[id]", params: { id: String(id) } });
  }
  function openStore(id: number, gtin?: string, quantity?: number) {
    setReviewFlow(undefined);
    if (gtin) {
      setDiscard(undefined);
      router.replace({
        pathname: "/store/[id]",
        params: {
          id: String(id),
          gtin,
          ...(quantity !== undefined &&
          Number.isSafeInteger(quantity) &&
          quantity >= 1 &&
          quantity <= 10000
            ? { quantity: String(quantity) }
            : {}),
        },
      });
    } else openCanonicalStore(id);
  }
  function openDiscoveryStore(id: number) {
    setDiscard(undefined);
    setReviewFlow(undefined);
    setOpenedDiscoveryStore(id);
    router.push({
      pathname: "/store/[id]",
      params: { id: String(id), from: "discovery" },
    });
  }
  function openCampaign(storeId: number, campaignId: number) {
    setDiscard(undefined);
    setReviewFlow(undefined);
    setOpenedDiscoveryStore(storeId);
    router.push({
      pathname: "/store/[id]",
      params: {
        id: String(storeId),
        campaign: String(campaignId),
        from: "discovery",
      },
    });
  }
  function openProduct(storeId: number, itemId: number, measured = false) {
    setDiscard(undefined);
    setReviewFlow(undefined);
    setOpenedProduct({ storeId, itemId });
    router.push({
      pathname: "/store/[id]",
      params: {
        id: String(storeId),
        ...(measured
          ? { measuredItem: String(itemId) }
          : { item: String(itemId) }),
        from: "product-search",
      },
    });
  }
  function openDiscoveryProduct(storeId:number,itemId:number,measured:boolean){
    setDiscard(undefined);
    setReviewFlow(undefined);
    setOpenedDiscoveryStore(storeId);
    router.push({pathname:"/store/[id]",params:{
      id:String(storeId),from:"discovery",
      ...(measured?{measuredItem:String(itemId)}:{item:String(itemId)}),
    }});
  }
  const fromProductSearch =
    from === "product-search" &&
    productSearchOpen &&
    openedProduct?.storeId === Number(shop) &&
    openedProduct.itemId === (sharedId ?? measuredId);
  function returnToDiscovery() {
    if (fromProductSearch && router.canGoBack()) router.back();
    else if (
      from === "discovery" &&
      openedDiscoveryStore === Number(shop) &&
      router.canGoBack()
    )
      router.back();
    else if (from === "notifications")
      router.replace({
        pathname: "/",
        params: { account: "1", accountSection: "offerAlerts" },
      });
    else if (from === "offer-alerts")
      router.replace({
        pathname: "/",
        params: { account: "1", accountSection: "offerAlerts" },
      });
    else if (from === "saved-carts")
      router.canGoBack()
        ? router.back()
        : router.replace({ pathname: "/", params: { cart: "1" } });
    else if (from === "discovery")
      router.replace({ pathname: "/", params: { browse: "1" } });
    else if (from === "banner-offers")
      router.replace({
        pathname: "/",
        params: {
          bannerOffers: "1",
          ...(bannerPageCursor
            ? { bannerCursor: String(bannerPageCursor) }
            : {}),
        },
      });
    else if (from === "campaigns")
      router.replace({
        pathname: "/",
        params: {
          campaigns: "1",
          ...(cursor ? { campaignCursor: String(cursor) } : {}),
        },
      });
    else router.replace("/");
  }
  const storeBackLabel =
    from === "notifications"
      ? "العودة إلى الإشعارات"
      : from === "offer-alerts"
        ? "العودة إلى تنبيهات المنتجات"
        : from === "saved-carts"
          ? "العودة إلى سلاتي"
          : fromProductSearch
            ? "العودة إلى نتائج المنتجات"
            : from === "discovery"
              ? "العودة إلى المتاجر"
              : from === "banner-offers"
                ? "العودة إلى اللافتات"
                : from === "campaigns"
                  ? "العودة إلى العروض"
                  : currentReview
                    ? "العودة إلى مراجعة السلال"
                    : "كل المتاجر";
  function continueReview(id: number) {
    setReviewFlow((value) =>
      value && value.owner === scope ? { ...value, selectedStore: id } : value,
    );
    openCanonicalStore(id);
  }
  const selectedJourney =
    currentReview && journey?.journeyId === currentReview.journeyId
      ? journey
      : previousJourneys.find(
          (item) => item.journeyId === currentReview?.journeyId,
        );
  const cartLines = Object.entries(storesForScope).flatMap(([store, cart]) =>
    Object.values(cart).map((line) => ({
      storeId: Number(store),
      itemId: line.itemId,
      quantity: draftQuantity(line) ?? 0,
    })),
  );
  if (shop === undefined && savedLists === "1")
    return (
      <SavedShoppingLists
        key={scope ?? "guest"}
        api={api}
        session={session}
        cartLines={cartLines}
        disabled={busy}
        cartDisabled={!draftReady || busy}
        memoryOnly={memoryOnly && !!owner}
        onAdd={(groups) =>
          !busy &&
          draftReady &&
          editMany(owner, (stores) => addSharedList(stores, groups))
        }
        onLogin={() => router.push({ pathname: "/", params: { account: "1" } })}
        onBack={() =>
          router.replace({
            pathname: "/",
            params: from === "more" ? { account: "1" } : { cart: "1" },
          })
        }
        onCart={() => router.replace({ pathname: "/", params: { cart: "1" } })}
      />
    );
  if (shop === undefined && sharedList !== undefined)
    return (
      <SharedShoppingList
        key={`${owner ?? "guest"}:${String(sharedList)}`}
        value={typeof sharedList === "string" ? sharedList : ""}
        api={api}
        disabled={!draftReady || busy}
        memoryOnly={memoryOnly && !!owner}
        onAdd={(groups) =>
          !busy &&
          draftReady &&
          editMany(owner, (stores) => addSharedList(stores, groups))
        }
        onBack={() =>
          router.replace({ pathname: "/", params: { browse: "1" } })
        }
        onCart={() => router.replace({ pathname: "/", params: { cart: "1" } })}
      />
    );
  if (shop === undefined && bannerOffers === "1")
    return (
      <PublicBannerBrowser
        api={api}
        cursor={bannerPageCursor}
        onOpen={(storeId) =>
          router.replace({
            pathname: "/store/[id]",
            params: {
              id: String(storeId),
              from: "banner-offers",
              ...(bannerPageCursor
                ? { bannerCursor: String(bannerPageCursor) }
                : {}),
            },
          })
        }
      />
    );
  if (shop === undefined && campaignPage === "1")
    return (
      <PublicCampaignBrowser
        api={api}
        cursor={cursor}
        onOpen={(storeId, campaignId) =>
          router.push({
            pathname: "/store/[id]",
            params: {
              id: String(storeId),
              campaign: String(campaignId),
              from: "campaigns",
              ...(cursor ? { campaignCursor: String(cursor) } : {}),
            },
          })
        }
      />
    );
  if (shop === undefined && favorites === "1")
    return (
      <Stack gap="lg">
        {from === "more" ? (
          <Button
            variant="ghost"
            onPress={() =>
              router.replace({ pathname: "/", params: { account: "1" } })
            }
          >
            العودة إلى إدارة الحساب
          </Button>
        ) : null}
        <ItemTitle>المفضلة</ItemTitle>
        {scope && session ? (
          <>
            <FavoriteStores
              key={scope}
              client={api}
              session={session}
              onOpen={openStore}
              initialOpen
            />
            <FavoriteOffers
              key={`${scope}:offers`}
              client={api}
              session={session}
              onOpen={openProduct}
            />
          </>
        ) : (
          <Stack background="surface" padding="lg" radius="card" gap="sm">
            <Body color="muted">سجّل الدخول لعرض متاجرك المفضلة.</Body>
            <Button
              variant="primary"
              onPress={() =>
                router.replace({ pathname: "/", params: { account: "1" } })
              }
            >
              تسجيل الدخول
            </Button>
          </Stack>
        )}
      </Stack>
    );
  if (shop === undefined && cartPage === "1" && !currentReview)
    return (
      <Stack gap="lg">
        {from === "orders" ? (
          <CustomerOrderTabs active="carts" disabled={busy} />
        ) : null}
        <Stack gap="xs">
          <ItemTitle>سلتي</ItemTitle>
          <Body color="muted">
            راجع سلال المتاجر وافتح كل متجر لتعديل أصنافه.
          </Body>
        </Stack>
        <ShoppingListShare lines={cartLines} disabled={!draftReady || busy} />
        <Button
          variant="secondary"
          disabled={busy}
          onPress={() =>
            router.push({
              pathname: "/",
              params: { savedLists: "1", from: "cart" },
            })
          }
        >
          قوائم التسوق المحفوظة
        </Button>
        {Object.values(storesForScope).some(
          (c) => Object.keys(c).length > 0,
        ) ? (
          <BasketReview
            carts={storesForScope}
            shop={api.shop}
            busy={busy}
            onOpen={(id) => {
              setReviewFlow(undefined);
              router.push({
                pathname: "/store/[id]",
                params: { id: String(id), from: "saved-carts" },
              });
            }}
            onClose={() =>
              router.replace(
                from === "orders"
                  ? { pathname: "/", params: { orders: "1" } }
                  : "/",
              )
            }
            closeLabel={from === "orders" ? "العودة إلى طلباتي" : undefined}
            outcomes={[]}
            stores={stores ?? []}
            reminder={
              scope && session && draftReady ? (
                <BasketReminderReview
                  key={scope}
                  client={api}
                  session={session}
                  scope={scope}
                  carts={storesForScope}
                  busy={busy}
                />
              ) : undefined
            }
          />
        ) : (
          <Stack background="surface" radius="card" padding="lg" gap="sm">
            <Body color="muted">سلتك فارغة حالياً.</Body>
            <Button variant="primary" onPress={() => router.replace("/")}>
              تصفح المتاجر
            </Button>
            {from === "orders" ? (
              <Button
                variant="ghost"
                onPress={() =>
                  router.replace({ pathname: "/", params: { orders: "1" } })
                }
              >
                العودة إلى طلباتي
              </Button>
            ) : null}
          </Stack>
        )}
        {scope &&
        draftReady &&
        Object.values(storesForScope).some((c) => Object.keys(c).length > 0) ? (
          <Button
            variant="primary"
            disabled={busy || !canCheckout}
            onPress={() => {
              setReviewFlow({
                owner: scope,
                journeyId: uuid.v4(),
                outcomes: [],
              });
              router.replace("/");
            }}
          >
            مراجعة سلال المتاجر
          </Button>
        ) : null}
        {journey && scope ? (
          <Button disabled={busy} onPress={() => resumeJourney(journey)}>
            استعادة نتائج مراجعة السلال
          </Button>
        ) : null}
        {activeAttempts[0] ? (
          <Button
            disabled={busy}
            onPress={() => {
              const first = activeAttempts[0];
              if (first) showRecovery(first.requestId);
            }}
          >
            المحاولات المحفوظة ({activeAttempts.length})
          </Button>
        ) : null}
        {scope && previousJourneys.length > 0 ? (
          <Stack
            gap="md"
            background="surface"
            padding="lg"
            radius="card"
            borderWidth={1}
            borderColor="border"
          >
            <Row alignItems="center" gap="sm">
              <Stack flex={1} gap="xs">
                <ItemTitle>مراجعات السلال السابقة</ItemTitle>
                <Body color="muted">
                  استعرض نتائج المراجعات المحفوظة واستعدها عند الحاجة.
                </Body>
              </Stack>
              <Button
                compact
                variant="tonal"
                expanded={historyOpen}
                onPress={() =>
                  setHistoryView({ scope, open: !historyOpen, count: 5 })
                }
              >
                {historyOpen ? "إخفاء السجل" : "عرض السجل"}
              </Button>
            </Row>
            {historyOpen ? (
              <>
                {previousJourneys.slice(0, historyCount).map((item) => {
                  const recorded = item.stores.filter(
                    (store) => store.state === "recorded",
                  ).length;
                  const pendingCount = item.stores.filter(
                    (store) => store.state === "pending",
                  ).length;
                  const closed = item.stores.filter(
                    (store) => store.state === "closed",
                  ).length;
                  return (
                    <Row
                      key={item.journeyId}
                      testID={`journey-history-${item.journeyId}`}
                      alignItems="center"
                      gap="sm"
                      borderTopWidth={1}
                      borderColor="border"
                      padding="sm"
                    >
                      <Stack flex={1} gap="xs">
                        <Body emphasis="strong">
                          {formatDate(item.createdAt)}
                        </Body>
                        <Body color="muted">
                          {recorded} طلبات مسجلة · {pendingCount} قيد المتابعة ·{" "}
                          {closed} منتهية
                        </Body>
                        <Body color="muted">#{item.journeyId.slice(0, 8)}</Body>
                      </Stack>
                      <Button
                        compact
                        variant="ghost"
                        disabled={busy || !canCheckout}
                        onPress={() => resumeJourney(item)}
                      >
                        عرض المراجعة
                      </Button>
                    </Row>
                  );
                })}
                {historyCount < previousJourneys.length ? (
                  <Button
                    compact
                    variant="secondary"
                    onPress={() =>
                      setHistoryView({
                        scope,
                        open: true,
                        count: historyCount + 5,
                      })
                    }
                  >
                    عرض المزيد من السجل
                  </Button>
                ) : null}
                {historyCount >= previousJourneys.length &&
                journeyHistory.length === 20 &&
                !olderPage?.exhausted ? (
                  <Button
                    compact
                    disabled={busy || !canCheckout}
                    onPress={() =>
                      commit(async (client, session) => {
                        const before =
                          olderHistory.at(-1)?.journeyId ?? historyCursor;
                        if (!before) return "لا توجد مراجعات أقدم.";
                        const page = await client.checkoutJourneyHistory(
                          session,
                          before,
                        );
                        setOlderHistoryState({
                          owner: scope,
                          cursor: historyCursor,
                          items: [...olderHistory, ...page],
                          exhausted: page.length < 20,
                        });
                        setHistoryView({
                          scope,
                          open: true,
                          count: historyCount + 5,
                        });
                        return page.length
                          ? "تم تحميل مراجعات أقدم."
                          : "لا توجد مراجعات أقدم.";
                      }, "تعذر تحميل مراجعات أقدم.")
                    }
                  >
                    تحميل مراجعات أقدم
                  </Button>
                ) : null}
              </>
            ) : null}
          </Stack>
        ) : null}
      </Stack>
    );
  if (shop === undefined && currentReview)
    return (
      <Stack gap="md">
        {selectedJourney ? (
          <Stack gap="sm" padding="md" radius="card" background="surface">
            <ItemTitle>حالة متاجر هذه المراجعة</ItemTitle>
            {selectedJourney.stores.map((store) => (
              <Stack
                key={store.requestId}
                testID={`checkout-journey-${store.requestId}`}
                gap="xs"
              >
                <Body>
                  المتجر رقم {store.storeId}:{" "}
                  {store.state === "recorded"
                    ? "طلب مسجّل"
                    : store.state === "closed"
                      ? "أُنهيت المحاولة دون طلب"
                      : "محاولة محفوظة بانتظار المتابعة"}
                </Body>
                {store.state === "pending" ? (
                  <Button
                    disabled={busy}
                    onPress={() => showRecovery(store.requestId)}
                  >
                    عرض المحاولة المحفوظة
                  </Button>
                ) : null}
              </Stack>
            ))}
          </Stack>
        ) : null}
        <BasketReview
          key={currentReview.owner}
          carts={storesForScope}
          shop={api.shop}
          busy={busy}
          onOpen={continueReview}
          onClose={() => setReviewFlow(undefined)}
          outcomes={currentReview.outcomes}
          stores={stores ?? []}
          reminder={
            scope && session && draftReady ? (
              <BasketReminderReview
                key={scope}
                client={api}
                session={session}
                scope={scope}
                carts={storesForScope}
                busy={busy}
              />
            ) : undefined
          }
        />
      </Stack>
    );

  return (
    <Stack gap="lg">
      {shop !== undefined ? (
        <StoreMetadata
          store={
            data && typeof data === "object" && !Array.isArray(data)
              ? data.store
              : undefined
          }
        />
      ) : null}
      {shop === undefined ? receiptLink : null}
      {memoryOnly && owner ? (
        <Body role="status" color="warning">
          حفظ السلة غير متاح. تبقى التعديلات الحالية في هذه الجلسة فقط.
        </Body>
      ) : null}
      {reminderStorageBlocked && owner ? (
        <Body role="alert" color="warning">
          تعذّر حفظ حالة تذكير السلة بأمان. أعد المحاولة بعد إتاحة التخزين
          المحلي.
        </Body>
      ) : null}
      {shop !== undefined && (!detail || String(detail.store.id) !== shop) ? (
        <Row gap="sm" flexWrap="wrap">
          <Button variant="ghost" disabled={busy} onPress={returnToDiscovery}>
            {storeBackLabel}
          </Button>
          <Button
            variant="ghost"
            disabled={busy || loading}
            onPress={() => setRefresh((n) => n + 1)}
          >
            {error
              ? "إعادة المحاولة"
              : shop === undefined
                ? "تحديث المتاجر"
                : "تحديث المتجر والعروض"}
          </Button>
        </Row>
      ) : null}
      {!canCheckout ? (
        <Stack gap="xs">
          <Body role="alert" color="warning">
            تعذرت قراءة محاولات الشراء. أعد تحديث الحساب قبل متابعة الحجز.
          </Body>
          <Button
            variant="secondary"
            disabled={busy}
            onPress={onRetryCheckoutRead}
          >
            إعادة قراءة محاولات الشراء
          </Button>
        </Stack>
      ) : null}
      {error ? (
        <Stack background="warningSurface" radius="card" padding="lg" gap="sm">
          <Body color="warning" role="alert">
            {shop === undefined
              ? "تعذّر عرض المتاجر."
              : unavailable
                ? "هذا المتجر غير متاح حاليًا."
                : "تعذّر عرض المتجر."}
          </Body>
          {shop === undefined ? (
            <Button
              variant="ghost"
              disabled={busy || loading}
              onPress={() => setRefresh((n) => n + 1)}
            >
              إعادة المحاولة
            </Button>
          ) : null}
          {canDiscard &&
            (confirmDiscard ? (
              <Stack gap="sm">
                <Body>
                  يؤثر إفراغ السلة على هذا المتجر فقط. لا يغيّر أي طلب مسجّل.
                </Body>
                <Button
                  variant="danger"
                  disabled={busy}
                  onPress={() => {
                    updateCart(unavailableId, () => ({}));
                    setDiscard(undefined);
                  }}
                >
                  تأكيد إفراغ السلة
                </Button>
                <Button disabled={busy} onPress={() => setDiscard(undefined)}>
                  تراجع
                </Button>
              </Stack>
            ) : (
              <Button
                variant="ghost"
                disabled={busy}
                onPress={() => setDiscard({ owner, id: unavailableId })}
              >
                إفراغ سلة المتجر غير المتاح
              </Button>
            ))}
        </Stack>
      ) : shop === undefined && matches ? (
        <StoreDiscoveryResults
          searchMode={searchMode}
          api={api}
          session={session}
          scope={scope}
          filtersOpen={location === "1"}
          onToggleFilters={() =>
            router.setParams({ location: location === "1" ? "0" : "1" })
          }
          browseOnly={browse === "1"}
          onRefresh={() => setRefresh((n) => n + 1)}
          refreshing={loading}
          allStores={stores ?? []}
          stores={matches}
          serviceAreas={serviceAreas}
          serviceAreasState={serviceAreasState}
          onRetryServiceAreas={() => setServiceAreasRefresh((n) => n + 1)}
          campaigns={campaigns}
          banners={banners}
          offerBanners={offerBanners}
          offerBannersFailed={offerFeed.state==="failed"}
          onRetryOfferBanners={()=>setRefresh(n=>n+1)}
          carts={storesForScope}
          query={query}
          busy={busy}
          filters={filters}
          onFilters={changeFilters}
          favoriteOnly={favoriteOnly}
          favoriteStatus={favoriteStores.status}
          onFavoriteOnly={(value) =>
            setFavoriteScope(value ? scope : undefined)
          }
          onFavoriteRefresh={favoriteStores.refresh}
          onClearFilters={() => {
            changeFilters({});
            setFavoriteScope(undefined);
          }}
          onQuery={setQuery}
          onOpen={openStore}
          onOpenCard={openDiscoveryStore}
          onOpenCampaign={openCampaign}
          productSearch={productSearch}
          order={visibleOrder}
          onOrder={setStoreOrder}
          nearby={visibleNearby}
          browsingAddressId={browsingLocation?.address?.scope===scope?browsingLocation?.address?.id:undefined}
          browsingAreaId={browsingLocation?.address?.scope===scope?browsingLocation?.area?.serviceAreaId:undefined}
          onNearby={selectNearby}
          requestedPage={storePage.key === storePageKey ? storePage.page : 0}
          onPage={(page) => setStorePage({ key: storePageKey, page })}
          productSearchOpen={productSearchOpen}
          setProductSearchOpen={setProductSearchOpen}
          onOpenProduct={openProduct}
          onOpenDiscoveryProduct={openDiscoveryProduct}
          cartReady={draftReady}
          onChangeOffer={(offer,delta)=>{
            if(!draftReady||busy||!stores?.some(store=>store.id===offer.storeId&&acceptsOrders(store))&&delta===1)return false;
            return editMany(owner,stores=>{
              const next=changeDiscoveryOffer(stores[offer.storeId]??{},offer,delta);
              return next?{...stores,[offer.storeId]:next}:null;
            });
          }}
        />
      ) : detail && String(detail.store.id) === shop ? (
        <Stack gap="md">
          {loading ? (
            <Body role="status" color="muted">
              جارٍ تحديث المتجر والعروض. انتظر قبل تأكيد الطلب.
            </Body>
          ) : checkingStore ? (
            <Body role="status" color="muted">
              جارٍ التحقق من حالة المتجر. انتظر قبل تأكيد الطلب.
            </Body>
          ) : null}
          {missingCart && failedLookup ? (
            <Stack gap="sm">
              <Body role="alert">تعذر تحديث منتجات السلة.</Body>
              <Button
                onPress={() => {
                  setLookup(undefined);
                  setLookupAttempt((n) => n + 1);
                }}
              >
                إعادة تحديث السلة
              </Button>
            </Stack>
          ) : null}
          <StoreExperience
            distanceText={storeDistance}
            discountRevision={refresh}
            onBack={returnToDiscovery}
            backLabel={storeBackLabel}
            onRefresh={() => setRefresh((n) => n + 1)}
            refreshDisabled={busy || loading}
            onRefreshSavedAddresses={onRetryCheckoutRead}
            sharedId={sharedId}
            sharedCampaignId={sharedCampaignId}
            initialMeasuredItem={measuredId}
            initialInquiryOpen={openInquiry === "1"}
            initialInvoiceOpen={cartPage === "1"}
            initialPickup={pickupPage === "1"}
            initialQuantity={
              gtin &&
              /^[0-9]{14}$/.test(gtin) &&
              requestedQuantity &&
              /^[1-9][0-9]{0,4}$/.test(requestedQuantity) &&
              Number(requestedQuantity) <= 10000
                ? Number(requestedQuantity)
                : undefined
            }
            initialQuery={gtin && /^[0-9]{14}$/.test(gtin) ? gtin : undefined}
            api={api}
            session={session}
            scope={scope}
            key={`${String(owner ?? "guest")}:${detail.store.id}:${sharedId ?? ""}:${sharedCampaignId ?? ""}:${gtin ?? ""}:${requestedQuantity ?? ""}:${measuredItem ?? ""}:${openInquiry ?? ""}:${pickupPage ?? ""}`}
            ratingControl={
              <StoreRatingSummary
                compact
                hero
                client={api}
                id={detail.store.id}
              />
            }
            favoriteControl={
              <Row gap="xs" alignItems="center" flexWrap="nowrap">
                <FavoriteButton
                  compact
                  hero
                  key={`${scope ?? "guest"}:${detail.store.id}`}
                  client={api}
                  session={session}
                  id={detail.store.id}
                  onSignIn={() =>
                    router.push({ pathname: "/", params: { account: "1" } })
                  }
                />
                <StoreOfferFollowControl
                  hero
                  key={`${scope ?? "guest"}:${detail.store.id}:follow`}
                  client={api}
                  session={session}
                  storeId={detail.store.id}
                />
              </Row>
            }
            store={detail.store}
            offers={detail.offers}
            complete={detail.complete}
            onNextPage={nextCataloguePage}
            onRequestAll={requestAll}
            cart={cart}
            review={review}
            policies={policies}
            busy={busy || loading || missingCart || checkingStore}
            locked={!draftReady || missingCart}
            canCheckout={canCheckout}
            signedIn={!!scope}
            savedAddresses={savedAddresses}
            onChange={change}
            onAddBundle={(bundle) => {
              if (!draftReady || !canCheckout || missingCart || busy)
                return false;
              const next = addBundleToCart(cart, bundle);
              if (!next) return false;
              for (const c of bundle.components) remember(c.offer);
              updateCart(
                detail.store.id,
                (prev) => addBundleToCart(prev, bundle) ?? prev,
              );
              return true;
            }}
            onEdit={(item, raw) => {
              remember(item);
              updateCart(detail.store.id, (prev) => editLine(prev, item, raw));
            }}
            onReview={(item) => {
              remember(item);
              updateCart(detail.store.id, (prev) => reviewLine(prev, item));
            }}
            onRemove={(id) =>
              updateCart(detail.store.id, (prev) => removeLine(prev, id))
            }
            onClear={() => updateCart(detail.store.id, () => ({}))}
            onApplyBudget={(quantities, budget) => {
              if (!draftReady || missingCart || busy || !review.valid)
                return false;
              let applied = false;
              const saved = edit(
                owner,
                detail.store.id,
                (current) => {
                  const next = applyBudgetPlan(
                    current,
                    review.items,
                    quantities,
                    budget,
                  );
                  if (!next) return current;
                  applied = true;
                  return next;
                },
                true,
              );
              return applied && saved;
            }}
            onMeasuredRecovery={(
              offer,
              measurement,
              pickup,
              requestId,
              policies,
              preparationNote,
              discount,
              finalSubtotalMinor,
            ) => {
              if (!scope) return;
              setMeasuredRecovery({
                scope,
                body: measuredCheckoutBody(
                  detail.store.id,
                  offer,
                  measurement,
                  pickup,
                  requestId,
                  policies,
                  preparationNote,
                  discount,
                  finalSubtotalMinor,
                ),
              });
              showRecovery(requestId);
            }}
            onMeasuredCheckout={(
              offer,
              measurement,
              pickup,
              requestId,
              policies,
              preparationNote,
              discount,
              finalSubtotalMinor,
            ) => {
              if (
                loading ||
                checkingStore ||
                busy ||
                !scope ||
                !canCheckout ||
                !detail.store.pickupEnabled ||
                !acceptsOrders(detail.store)
              )
                return false;
              reserve(
                measuredCheckoutBody(
                  detail.store.id,
                  offer,
                  measurement,
                  pickup,
                  requestId,
                  policies,
                  preparationNote,
                  discount,
                  finalSubtotalMinor,
                ),
              );
              return true;
            }}
            onCheckout={(choice) => {
              if (
                !loading &&
                !checkingStore &&
                !missingCart &&
                review.valid &&
                choice.expectedTotalMinor !== undefined &&
                acceptsOrders(detail.store)
              )
                reserve({
                  storeId: detail.store.id,
                  requestId: uuid.v4(),
                  items: review.items,
                  ...choice,
                  expectedTotalMinor: choice.expectedTotalMinor,
                });
            }}
          />
        </Stack>
      ) : (
        <Loading />
      )}
    </Stack>
  );
}
