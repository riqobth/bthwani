// Store and cart composition adapted from Delivery Plus's ScreenHeader,
// Card, QuantityStepper and CartScreen patterns. BTHWANI retains its exact
// quantity drafts, offer review and server-owned checkout protocol.
import type {
  CustomerAddress,
  HandoverMethod,
  MeasuredQuantity,
  Offer,
  PublicBundle,
  PublicComplement,
  PublishedStore,
  productClient,
  Session,
  StorePolicyRevisions,
  VariableOffer,
} from "@bthwani/api-client";
import {
  availableHandover,
  formatComparisonPrice,
  formatMoney,
  type StoreAppearance,
} from "@bthwani/api-client";
import { layout, onColor, radii, spacing } from "@bthwani/design-system";
import {
  Body,
  Button,
  ItemTitle,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import {
  OfferCard,
  offerDisplayTitle,
  StorefrontOfferGrid,
} from "@bthwani/ui/offer-card";
import { StorePreparationEstimate } from "@bthwani/ui/preparation-estimate";
import { StoreInquiry } from "@bthwani/ui/store-inquiry";
import { StoreSections } from "@bthwani/ui/store-sections";
import { StoreShare } from "@bthwani/ui/store-share";
import { StoreCategoryNavigation } from "@bthwani/ui/storefront-categories";
import { preferredHandover } from "@bthwani/ui/storefront-fulfillment";
import {
  StorefrontHeader,
  StorefrontSurface,
} from "@bthwani/ui/storefront-header";
import { StoreOverview } from "@bthwani/ui/storefront-overview";
import { useDesignTheme } from "@bthwani/ui/theme";
import Feather from "@expo/vector-icons/Feather";
import MaterialCommunityIcons from "@expo/vector-icons/MaterialCommunityIcons";
import { Image as ExpoImage } from "expo-image";
import { router } from "expo-router";
import {
  type ReactNode,
  useCallback,
  useEffect,
  useMemo,
  useState,
} from "react";
import {
  Modal,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  useWindowDimensions,
  View,
} from "react-native";
import { SafeAreaView } from "react-native-safe-area-context";
import type { BudgetQuantities } from "../cart/budget-plan";
import {
  type Cart,
  draftQuantity,
  type reviewCart,
  sameOffer,
} from "../cart/cart";
import { BlockedStoreCart } from "../checkout/BlockedStoreCart";
import {
  CartReview,
  type CheckoutChoice,
  useCartReviewDraft,
} from "../checkout/CartReview";
import {
  type InvoiceAction,
  InvoiceFooter,
  InvoiceFooterContext,
} from "../checkout/InvoiceFooter";
import type { useStorePolicyReview } from "../checkout/StorePolicyReview";
import type { AutomaticDiscountReview } from "../checkout/usePublicDiscount";
import { StoreMarketingCampaigns } from "../discovery/content/MarketingCampaigns";
import { useOfferFavorites } from "../discovery/favorites/FavoriteOffers";
import { OfferAlertControl } from "../discovery/OfferAlertControl";
import {
  browseStoreOffers,
  filterProductCategory,
  type OfferOrder,
  storeProductCategories,
} from "../discovery/products/offer-search";
import { useProductCategories } from "../discovery/useProductCategories";
import { useStoreMedia } from "../discovery/useStoreMedia";
import { useCustomerCartDock } from "../home/CustomerCartDock";
import { ProductReportButton } from "../support/ProductReportButton";
import { ContactOnlyStore } from "./ContactOnlyStore";
import { MeasuredOffers } from "./MeasuredOffers";
import type { MeasuredPayment } from "../checkout/measured-checkout";
import type { MeasuredPickup } from "./measured-pickup";
import { NextOpening } from "./NextOpening";
import {
  AllergenDisclosure,
  AllergenReadStatus,
  useOfferAllergens,
} from "./OfferAllergens";
import { OfferComplements } from "./OfferComplements";
import { ProductRatingSummary } from "./ProductRatingSummary";
import { pickupIntentUnavailable } from "./pickup-intent";
import { StoreBundles } from "./StoreBundles";
import { StoreBusinessContact } from "./StoreBusinessContact";
import { StoreCouponRecipient } from "./StoreCouponRecipient";
import { StoreInformationPages } from "./StoreInformationPages";
import { StoreMeasuredSearchResults } from "./StoreMeasuredSearchResults";
import { StoreProductOptions } from "./StoreProductOptions";
import { StoreProductSearch } from "./StoreProductSearch";
import { useMeasuredStoreSearch } from "./useMeasuredStoreSearch";
import {
  type PublishedBusinessContact,
  useStoreBusinessContact,
} from "./useStoreBusinessContact";
import {
  type StoreOfferCollection,
  useStoreOfferCollection,
} from "./useStoreOfferCollection";

// Enatega CartItem uses a quantity-change scale response. Adapt the same
// interaction to the authoritative reviewed total with no timeout, no change
// to its text/amount, and system reduced-motion support.
type StoreExperienceProps = Omit<
  Parameters<typeof StoreExperienceContent>[0],
  "contact" | "retryContact"
>;

export function StoreExperience(props: StoreExperienceProps) {
  const { api, store, onBack, backLabel } = props;
  const { contact, retry } = useStoreBusinessContact(api, store.id);
  if (contact?.contactOnly)
    return (
      <ContactOnlyStore
        api={api}
        session={props.session}
        store={store}
        contact={contact}
        offers={props.offers}
        complete={props.complete}
        onNextPage={props.onNextPage}
        cartPanel={
          props.review.lines.length ? (
            <BlockedStoreCart
              review={props.review}
              busy={props.busy}
              locked={props.locked}
              onRemove={props.onRemove}
              onClear={props.onClear}
            />
          ) : null
        }
        onBack={onBack}
        backLabel={backLabel}
        initialInquiryOpen={props.initialInquiryOpen}
        onRefresh={() => {
          retry();
          props.onRefresh();
        }}
        sharedId={props.sharedId}
        initialQuery={props.initialQuery}
      />
    );
  const allowed = !!contact && !contact.contactOnly;
  return (
    <StoreExperienceContent
      {...props}
      contact={contact}
      retryContact={retry}
      onChange={(item, delta) => {
        if (allowed) props.onChange(item, delta);
      }}
      onEdit={(item, raw) => {
        if (allowed) props.onEdit(item, raw);
      }}
      onReview={(item) => {
        if (allowed) props.onReview(item);
      }}
      onAddBundle={(bundle) => allowed && props.onAddBundle(bundle)}
      onApplyBudget={(quantities, budget) =>
        allowed && props.onApplyBudget(quantities, budget)
      }
      onCheckout={(choice) => {
        if (allowed) props.onCheckout(choice);
      }}
      onMeasuredCheckout={(...args) =>
        allowed && props.onMeasuredCheckout(...args)
      }
      onRefresh={() => {
        retry();
        props.onRefresh();
      }}
    />
  );
}

function StoreExperienceContent({
  distanceText,
  discountRevision,
  contact,
  retryContact,
  policies,
  sharedId,
  sharedCampaignId,
  initialQuery,
  initialQuantity,
  initialMeasuredItem,
  initialInquiryOpen = false,
  initialInvoiceOpen = false,
  initialPickup = false,
  api,
  session,
  scope,
  store,
  offers,
  complete,
  onNextPage,
  onRequestAll,
  cart,
  review,
  busy,
  locked,
  canCheckout,
  signedIn,
  savedAddresses,
  onRefreshSavedAddresses,
  onChange,
  onEdit,
  onReview,
  onRemove,
  onClear,
  onApplyBudget,
  onCheckout,
  onMeasuredCheckout,
  onMeasuredRecovery,
  onAddBundle,
  favoriteControl,
  ratingControl,
  onBack,
  backLabel,
  onRefresh,
  refreshDisabled,
}: {
  contact: PublishedBusinessContact | null | undefined;
  distanceText?: string;
  retryContact: () => void;
  policies: ReturnType<typeof useStorePolicyReview>;
  sharedId?: number;
  sharedCampaignId?: number;
  initialQuery?: string;
  initialQuantity?: number;
  initialMeasuredItem?: number;
  initialInquiryOpen?: boolean;
  initialInvoiceOpen?: boolean;
  initialPickup?: boolean;
  api: ReturnType<typeof productClient>;
  session?: Session;
  scope?: string;
  favoriteControl?: ReactNode;
  ratingControl?: ReactNode;
  store: PublishedStore;
  offers: Offer[];
  complete: boolean;
  onNextPage: () => Promise<boolean>;
  onRequestAll: () => Promise<boolean>;
  cart: Cart;
  review: ReturnType<typeof reviewCart>;
  busy: boolean;
  locked: boolean;
  canCheckout: boolean;
  signedIn: boolean;
  savedAddresses: CustomerAddress[];
  onAddBundle: (bundle: PublicBundle) => boolean;
  onRefreshSavedAddresses: () => void;
  discountRevision?: number;
  onMeasuredCheckout: (
    offer: VariableOffer,
    measurement: MeasuredQuantity,
    pickup: MeasuredPickup,
    requestId: string,
    policies: StorePolicyRevisions,
    preparationNote?: { text: string; identityVersion: string },
    discount?: AutomaticDiscountReview,
    finalSubtotalMinor?: number,
    payment?: MeasuredPayment,
  ) => boolean;
  onMeasuredRecovery: (
    offer: VariableOffer,
    measurement: MeasuredQuantity,
    pickup: MeasuredPickup,
    requestId: string,
    policies: StorePolicyRevisions,
    preparationNote?: { text: string; identityVersion: string },
    discount?: AutomaticDiscountReview,
    finalSubtotalMinor?: number,
    payment?: MeasuredPayment,
  ) => void;
  onChange: (item: Offer, delta: number) => void;
  onEdit: (item: Offer, raw: string) => void;
  onReview: (item: Offer) => void;
  onRemove: (id: number) => void;
  onClear: () => void;
  onApplyBudget: (quantities: BudgetQuantities, budget: number) => boolean;
  onCheckout: (choice: CheckoutChoice) => void;
  onBack: () => void;
  backLabel: string;
  onRefresh: () => void;
  refreshDisabled: boolean;
}) {
  const shoppingLocked = locked || !contact || contact.contactOnly;
  const [handoverMethod, setHandoverMethod] = useState<HandoverMethod>(() =>
    initialPickup ? "pickup" : preferredHandover(store),
  );
  const [pickupRequested, setPickupRequested] = useState(initialPickup);
  const pickupUnavailable = pickupIntentUnavailable(
    pickupRequested,
    store.pickupEnabled,
  );
  function chooseHandover(method: HandoverMethod) {
    setPickupRequested(method === "pickup");
    setHandoverMethod(method);
  }
  const availableMethod = availableHandover(store, handoverMethod);
  useEffect(() => {
    if (!pickupUnavailable && availableMethod !== handoverMethod)
      setHandoverMethod(availableMethod);
  }, [availableMethod, handoverMethod, pickupUnavailable]);
  const pickupWarning = pickupUnavailable ? (
    <Stack gap="sm">
      <Body role="alert" color="warning">
        الاستلام الذي اخترته غير متاح حاليًا. حدّث توفر الاستلام قبل تأكيد الطلب.
      </Body>
      <Button
        variant="secondary"
        disabled={busy || refreshDisabled}
        onPress={onRefresh}
      >
        تحديث توفر الاستلام
      </Button>
      {availableHandover(store, "pickup") === "delivery" ? (
        <Button
          variant="secondary"
          disabled={busy || locked}
          onPress={() => chooseHandover("delivery")}
        >
          اختيار التوصيل بدلًا من الاستلام
        </Button>
      ) : null}
    </Stack>
  ) : null;
  const [query, setQuery] = useState(initialQuery ?? "");
  const [order, setOrder] = useState<OfferOrder>("original");
  const [orderOpen, setOrderOpen] = useState(false);
  const [categoriesOpen, setCategoriesOpen] = useState(false);
  const [categoriesBusy, setCategoriesBusy] = useState(false);
  const [categoriesFailed, setCategoriesFailed] = useState(false);
  const [categoryId, setCategoryId] = useState<number | null>(null);
  const [collection, setCollection] = useState<StoreOfferCollection>("all");
  const collectionRead = useStoreOfferCollection(
    api,
    store.id,
    session,
    scope,
    collection,
  );
  const categoryRead = useProductCategories(api, true);
  const [requestedPage, setRequestedPage] = useState(0);
  const [inspectedId, setInspectedId] = useState<number | null>(
    sharedId ?? null,
  );
  const [optionsMode, setOptionsMode] = useState(false);
  const [measuredComplement, setMeasuredComplement] = useState<number | null>(
    null,
  );
  const [searchOpen, setSearchOpen] = useState(false);
  const [fromSearch, setFromSearch] = useState(false);
  const [shared, setShared] = useState<Offer | "failed" | "missing">();
  const needsLookup =
    sharedId !== undefined &&
    inspectedId === sharedId &&
    !offers.some((o) => o.id === sharedId);
  useEffect(() => {
    if (!needsLookup || shared !== undefined) return;
    let live = true;
    void api.catalogueLookup(store.id, [sharedId]).then(
      (rows) => {
        if (live) setShared(rows.find((o) => o.id === sharedId) ?? "missing");
      },
      () => {
        if (live) setShared("failed");
      },
    );
    return () => {
      live = false;
    };
  }, [api, store.id, sharedId, needsLookup, shared]);
  const [failedModalImage, setFailedModalImage] = useState<string>();
  const [imageExpanded, setImageExpanded] = useState(false);
  const [searchResult, setSearchResult] = useState<{
    storeId: number;
    query: string;
    rows: Offer[];
  } | null>(null);
  const listedOffer =
    inspectedId !== null
      ? (offers.find((o) => o.id === inspectedId) ??
        searchResult?.rows.find((o) => o.id === inspectedId) ??
        collectionRead.rows.find((o) => o.id === inspectedId) ??
        (typeof shared === "object" && shared.id === inspectedId
          ? shared
          : undefined))
      : undefined;
  const allergenRead = useOfferAllergens(
    api,
    store.id,
    listedOffer && !optionsMode && !searchOpen ? listedOffer.id : null,
  );
  const inspectedOffer =
    allergenRead.detail?.kind === "fixed"
      ? allergenRead.detail.offer
      : listedOffer;
  const [pageBusy, setPageBusy] = useState(false);
  const [pageFailure, setPageFailure] = useState<
    | { kind: "next" }
    | { kind: "order"; value: OfferOrder }
    | { kind: "category"; id: number }
    | null
  >(null);
  useEffect(() => {
    if (Platform.OS !== "web" || (!inspectedOffer && !searchOpen)) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        event.preventDefault();
        setSearchOpen(false);
        setFromSearch(false);
        setInspectedId(null);
      }
    };
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, [inspectedOffer, searchOpen]);
  const [appearance, setAppearance] = useState<{
    id: number;
    value: StoreAppearance;
  } | null>();
  const [appearanceRetry, setAppearanceRetry] = useState(0);
  // biome-ignore lint/correctness/useExhaustiveDependencies: appearanceRetry explicitly retries the appearance read.
  useEffect(() => {
    let active = true;
    void api.publicStoreAppearance(store.id).then(
      (value) => {
        if (active) setAppearance({ id: store.id, value });
      },
      () => {
        if (active) setAppearance(null);
      },
    );
    return () => {
      active = false;
    };
  }, [api, store.id, appearanceRetry]);

  const [images, setImages] = useState<{ itemId: number; uri: string }[]>([]);
  const inspectedUri = inspectedOffer
    ? images.find((image) => image.itemId === inspectedOffer.id)?.uri
    : undefined;
  const { width } = useWindowDimensions();
  const wide = width >= 1100;
  const detailSheet = width < layout.workspace.breakpoint;
  const [invoiceOpen, setInvoiceOpen] = useState(initialInvoiceOpen);
  const [invoiceAction, setInvoiceAction] = useState<InvoiceAction | null>(
    null,
  );
  const checkoutDraft = useCartReviewDraft(
    store,
    scope ? `${scope}:${store.id}` : undefined,
    Object.keys(cart).join(","),
  );
  const setDock = useCustomerCartDock();
  const openInvoice = useCallback(() => setInvoiceOpen(true), []);
  const dockTotal =
    review.valid && review.total !== null && review.currency
      ? formatMoney(review.total, review.currency)
      : "تحتاج السلة إلى مراجعة";
  useEffect(() => {
    if (!setDock) return;
    setDock(
      !wide && !invoiceOpen && review.lines.length
        ? { total: dockTotal, open: openInvoice }
        : null,
    );
    return () => setDock(null);
  }, [setDock, wide, invoiceOpen, review.lines.length, dockTotal, openInvoice]);
  const theme = useDesignTheme();
  const storeMedia = useStoreMedia(api, [store.id]);
  const [source, setSource] = useState<
    { id: number; title: string } | "unavailable" | "failed"
  >();
  const [sourceRetry, setSourceRetry] = useState(0);
  const [attachedSource, setAttachedSource] = useState<number>();
  useEffect(() => {
    void sourceRetry;
    if (sharedCampaignId === undefined) return;
    let live = true;
    void api.publicCampaignDetail(store.id, sharedCampaignId, false).then(
      (c) => {
        if (live) setSource({ id: c.id, title: c.title });
      },
      (error) => {
        if (live)
          setSource(
            error instanceof Error && "status" in error && error.status === 404
              ? "unavailable"
              : "failed",
          );
      },
    );
    return () => {
      live = false;
    };
  }, [api, store.id, sharedCampaignId, sourceRetry]);
  const selectedSource =
    typeof source === "object" &&
    source.id === sharedCampaignId &&
    attachedSource === source.id
      ? source.id
      : undefined;
  const cartPanel = review.lines.length ? (
    <Stack gap="md">
      {sharedCampaignId !== undefined ? (
        <Stack
          gap="xs"
          padding="md"
          borderWidth={1}
          borderColor="border"
          radius="control"
        >
          {typeof source === "object" && source.id === sharedCampaignId ? (
            <>
              <Body emphasis="strong">{source.title}</Body>
              <Body color="muted">
                يمكنك إخبار المتجر أن رابط الحملة ساعدك في الوصول إلى الطلب.
                الاختيار لا يغيّر السعر أو يفعّل الكوبون.
              </Body>
              <Button
                compact
                variant="secondary"
                disabled={busy || locked}
                selected={selectedSource !== undefined}
                onPress={() =>
                  setAttachedSource(
                    selectedSource === undefined ? source.id : undefined,
                  )
                }
              >
                {selectedSource === undefined
                  ? "ربط الطلب بالحملة"
                  : "إلغاء ربط الطلب بالحملة"}
              </Button>
            </>
          ) : (
            <>
              <Body role="status" color="muted">
                {source === "unavailable"
                  ? "الحملة غير متاحة حاليًا. يمكنك متابعة الطلب."
                  : source === "failed"
                    ? "تعذر التحقق من الحملة. يمكنك متابعة الطلب."
                    : "جارٍ التحقق من الحملة…"}
              </Body>
              {source === "failed" ? (
                <Button
                  compact
                  onPress={() => {
                    setSource(undefined);
                    setSourceRetry((n) => n + 1);
                  }}
                >
                  إعادة التحقق
                </Button>
              ) : null}
            </>
          )}
        </Stack>
      ) : null}
      {pickupWarning}
      <CartReview
        discountRevision={discountRevision}
        key={store.id}
        onRefreshOffers={onRefresh}
        policies={policies}
        draft={checkoutDraft}
        api={api}
        session={session}
        scope={scope}
        review={review}
        busy={busy}
        locked={locked}
        canCheckout={
          canCheckout && !!contact && !contact.contactOnly && !pickupUnavailable
        }
        signedIn={signedIn}
        store={store}
        handoverMethod={availableMethod}
        onHandoverMethodChange={chooseHandover}
        savedAddresses={savedAddresses}
        onRefreshSavedAddresses={onRefreshSavedAddresses}
        onRemove={onRemove}
        onClear={onClear}
        onApplyBudget={onApplyBudget}
        onCheckout={(choice) => {
          if (!pickupUnavailable)
            onCheckout({
              ...choice,
              ...(selectedSource === undefined
                ? {}
                : { campaignId: selectedSource }),
            });
        }}
      />
    </Stack>
  ) : null;
  const [searchFailed, setSearchFailed] = useState<{
    storeId: number;
    query: string;
  } | null>(null);
  const [searchRetry, setSearchRetry] = useState(0);
  const normalizedQuery = query.trim();
  const measuredSearch = useMeasuredStoreSearch(api, store.id, normalizedQuery);
  // biome-ignore lint/correctness/useExhaustiveDependencies: searchRetry explicitly repeats the failed read.
  useEffect(() => {
    let live = true;
    if (!normalizedQuery)
      return () => {
        live = false;
      };
    const timer = setTimeout(() => {
      void api.searchStoreOffers(store.id, normalizedQuery).then(
        (rows) => {
          if (live) {
            setSearchResult({
              storeId: store.id,
              query: normalizedQuery,
              rows,
            });
            setSearchFailed(null);
          }
        },
        () => {
          if (live)
            setSearchFailed({ storeId: store.id, query: normalizedQuery });
        },
      );
    }, 250);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [api, store.id, normalizedQuery, searchRetry]);
  const currentSearch =
    searchResult?.storeId === store.id && searchResult.query === normalizedQuery
      ? searchResult
      : null;
  const failedSearch =
    searchFailed?.storeId === store.id &&
    searchFailed.query === normalizedQuery;
  const results = useMemo(() => {
    const matching =
      collection !== "all"
        ? collectionRead.rows
        : normalizedQuery
          ? (currentSearch?.rows ?? [])
          : offers;
    return browseStoreOffers(
      filterProductCategory(matching, categoryId, categoryRead.items),
      "",
      order,
      requestedPage,
    );
  }, [
    offers,
    normalizedQuery,
    currentSearch,
    order,
    requestedPage,
    categoryId,
    categoryRead.items,
    collection,
    collectionRead.rows,
  ]);
  const favoriteIds = [
    ...new Set([
      ...results.items.map((item) => item.id),
      ...(inspectedOffer ? [inspectedOffer.id] : []),
    ]),
  ];
  const offerFavorites = useOfferFavorites(api, session, scope, favoriteIds);
  async function toggleFavorite(id: number) {
    if (!session || !scope) {
      router.push({ pathname: "/", params: { account: "1" } });
      return;
    }
    if (await offerFavorites.toggle(id)) {
      if (collection === "favorites") collectionRead.retry();
    }
  }
  const productCategories = useMemo(
    () => storeProductCategories(offers, categoryRead.items),
    [offers, categoryRead.items],
  );
  const sectionTitle =
    collection === "favorites"
      ? "المفضلة"
      : collection === "popular"
        ? "الأكثر طلبًا"
        : collection === "newest"
          ? "الأحدث"
          : collection === "discounted"
            ? "المخفضة"
            : (productCategories.find(
                ({ category }) => category.id === categoryId,
              )?.path ?? "المنتجات المتاحة");
  const storeAppearance =
    appearance?.id === store.id ? appearance.value : undefined;
  function selectComplement(value: PublicComplement) {
    if (value.kind === "fixed") {
      setShared(value.offer);
      setInspectedId(value.offer.id);
      setOptionsMode(false);
      setSearchOpen(false);
      setFailedModalImage(undefined);
      setImageExpanded(false);
      setMeasuredComplement(null);
    } else {
      setInspectedId(null);
      setSearchOpen(false);
      setMeasuredComplement(value.offer.itemId);
    }
  }
  const measuredSearchResults = (
    <StoreMeasuredSearchResults
      search={measuredSearch}
      onSelect={(offer) => selectComplement({ kind: "measured", offer })}
    />
  );
  const renderInquiry = (id: number, title: string) => (
    <StoreInquiry
      key={id}
      client={api}
      session={session}
      storeId={store.id}
      itemId={id}
      itemTitle={title}
      onSignIn={() => router.push({ pathname: "/", params: { account: "1" } })}
    />
  );
  const measuredOffers = (
    <MeasuredOffers
      session={session}
      discountRevision={discountRevision}
      key={`${String(scope)}:${store.id}`}
      scope={scope}
      renderInquiry={renderInquiry}
      onComplement={selectComplement}
      policies={policies}
      api={api}
      store={store}
      initialCode={initialQuery}
      initialItem={initialMeasuredItem}
      renderOfferAlert={(itemId) => (
        <OfferAlertControl
          key={`${String(scope)}:${itemId}`}
          client={api}
          session={session}
          scope={scope}
          storeId={store.id}
          itemId={itemId}
        />
      )}
      busy={busy || locked}
      canCheckout={canCheckout}
      signedIn={signedIn}
      onSubmit={onMeasuredCheckout}
      onRecover={onMeasuredRecovery}
    />
  );
  const visibleImageIds = results.items.map((item) => item.id).join(",");
  useEffect(() => {
    let live = true;
    let timer: ReturnType<typeof setTimeout> | undefined;
    async function loadImages() {
      try {
        const rows = await api.publicCatalogImages(
          store.id,
          visibleImageIds.split(",").map(Number),
        );
        if (live) setImages(rows);
      } catch {
        if (live) setImages([]);
      }
      if (live) timer = setTimeout(() => void loadImages(), 60000);
    }
    setImages([]);
    if (visibleImageIds) void loadImages();
    return () => {
      live = false;
      if (timer !== undefined) clearTimeout(timer);
    };
  }, [api, store.id, visibleImageIds]);
  function search(value: string) {
    setQuery([...value].slice(0, 120).join(""));
    setRequestedPage(0);
    setPageFailure(null);
    setCollection("all");
  }
  function retrySearch() {
    setSearchFailed(null);
    setSearchResult(null);
    setSearchRetry((n) => n + 1);
  }
  function closeProductDialog() {
    setSearchOpen(false);
    setFromSearch(false);
    setInspectedId(null);
    setImageExpanded(false);
  }
  async function openCategories() {
    if (categoriesBusy) return;
    if (categoriesOpen && !categoriesFailed) {
      setCategoriesOpen(false);
      return;
    }
    setCategoriesOpen(true);
    setCategoriesFailed(false);
    if (complete) return;
    setCategoriesBusy(true);
    try {
      if (!(await onRequestAll())) setCategoriesFailed(true);
    } catch {
      setCategoriesFailed(true);
    } finally {
      setCategoriesBusy(false);
    }
  }
  async function selectCategory(id: number | null) {
    if (pageBusy) return;
    setPageFailure(null);
    if (id !== null && !complete && !normalizedQuery) {
      setPageBusy(true);
      try {
        if (!(await onRequestAll())) {
          setPageFailure({ kind: "category", id });
          return;
        }
      } catch {
        setPageFailure({ kind: "category", id });
        return;
      } finally {
        setPageBusy(false);
      }
    }
    setCollection("all");
    setCategoryId(id);
    setRequestedPage(0);
  }
  function selectCollection(value: StoreOfferCollection) {
    if (value === "favorites" && (!session || !scope)) {
      router.push({ pathname: "/", params: { account: "1" } });
      return;
    }
    setCollection(value);
    setCategoryId(null);
    setQuery("");
    setOrder("original");
    setRequestedPage(0);
    setPageFailure(null);
  }
  async function nextPage() {
    if (pageBusy) return;
    if (results.page + 1 < results.pages) {
      setRequestedPage(results.page + 1);
      return;
    }
    if (collection !== "all") {
      if (collectionRead.more) {
        await collectionRead.loadMore();
        setRequestedPage(results.page + 1);
      }
      return;
    }
    setPageBusy(true);
    setPageFailure(null);
    try {
      if (await onNextPage()) setRequestedPage(results.page + 1);
      else if (!complete) setPageFailure({ kind: "next" });
    } catch {
      setPageFailure({ kind: "next" });
    } finally {
      setPageBusy(false);
    }
  }
  async function changeOrder(value: OfferOrder) {
    if (pageBusy) return;
    setOrderOpen(false);
    setPageFailure(null);
    if (value !== "original" && !complete && collection === "all") {
      setPageBusy(true);
      try {
        if (!(await onRequestAll())) {
          setPageFailure({ kind: "order", value });
          return;
        }
      } catch {
        setPageFailure({ kind: "order", value });
        return;
      } finally {
        setPageBusy(false);
      }
    }
    setOrder(value);
    setRequestedPage(0);
  }
  return (
    <Stack gap="md">
      <StorefrontSurface shopping appearance={storeAppearance}>
        <StorefrontHeader
          shopping
          name={store.name}
          subtitle={`${store.activity} · ${store.city}`}
          appearance={storeAppearance}
          backLabel={backLabel}
          onBack={onBack}
          busy={busy}
          logoUri={
            storeMedia.rows[0]?.logo
              ? api.storeMediaImageUri(
                  store.id,
                  "logo",
                  storeMedia.rows[0].logo.digest,
                )
              : undefined
          }
          logoAlt={storeMedia.rows[0]?.logo?.alt}
          cartCount={review.lines.reduce(
            (sum, line) => sum + (draftQuantity(line) ?? 0),
            0,
          )}
          onSearch={() => setSearchOpen(true)}
          onCart={openInvoice}
          onAccount={() =>
            router.push({ pathname: "/", params: { account: "1" } })
          }
          shareAction={
            <StoreShare
              storeId={store.id}
              iconOnly
              circular
              statusColor={
                storeAppearance?.template === "featured"
                  ? onColor(storeAppearance.accent)
                  : theme.onBrand
              }
            />
          }
          inquiryAction={
            <StoreInquiry
              client={api}
              session={session}
              storeId={store.id}
              iconOnly
              initialOpen={initialInquiryOpen}
              onSignIn={() =>
                router.push({ pathname: "/", params: { account: "1" } })
              }
            />
          }
        />
        <StoreOverview
          shopping
          store={store}
          distanceText={distanceText}
          mapNavigation
          handoverMethod={availableMethod}
          onHandoverMethodChange={chooseHandover}
          handoverDisabled={busy || locked}
          media={storeMedia.rows[0]}
          mediaFailed={storeMedia.failed}
          onMediaRetry={storeMedia.retry}
          mediaImageUri={api.storeMediaImageUri}
          preparationControl={
            <StorePreparationEstimate hero client={api} storeId={store.id} />
          }
          storeActions={
            <Row gap="xs" alignItems="center" flexWrap="nowrap">
              {favoriteControl}
              <StoreInquiry
                client={api}
                session={session}
                storeId={store.id}
                iconOnly
                hero
                initialOpen={initialInquiryOpen}
                onSignIn={() =>
                  router.push({ pathname: "/", params: { account: "1" } })
                }
              />
            </Row>
          }
          onRetry={
            appearance === null
              ? () => setAppearanceRetry((n) => n + 1)
              : undefined
          }
        >
          {ratingControl}
        </StoreOverview>
        {pickupWarning}
      </StorefrontSurface>
      {contact ? (
        <StoreBusinessContact contact={contact} />
      ) : (
        <>
          {contact === null ? (
            <Stack gap="xs">
              <Body role="alert" color="warning">
                تعذّر التحقق من إمكانية الطلب من المتجر.
              </Body>
              <Button variant="secondary" onPress={retryContact}>
                إعادة التحقق
              </Button>
            </Stack>
          ) : (
            <Body role="status" color="muted">
              جارٍ التحقق من إمكانية الطلب…
            </Body>
          )}
        </>
      )}
      <StoreInformationPages key={store.id} api={api} storeId={store.id} />
      {needsLookup && !inspectedOffer ? (
        <Stack gap="xs">
          <Body role="status">
            {shared === "missing"
              ? "المنتج غير متاح حاليًا."
              : shared === "failed"
                ? "تعذر تحميل المنتج."
                : "جارٍ تحميل المنتج…"}
          </Body>
          {shared === "failed" ? (
            <Button onPress={() => setShared(undefined)}>
              إعادة تحميل المنتج
            </Button>
          ) : null}
          {shared === "missing" && sharedId !== undefined ? (
            <OfferAlertControl
              key={`${String(scope)}:${sharedId}`}
              client={api}
              session={session}
              scope={scope}
              storeId={store.id}
              itemId={sharedId}
            />
          ) : null}
        </Stack>
      ) : null}
      {!store.acceptingOrders ? (
        <Stack
          background="warningSurface"
          radius="card"
          padding="lg"
          gap="xs"
          borderWidth={1}
          borderColor="border"
        >
          <Body role="alert" color="warning" emphasis="strong">
            المتجر لا يستقبل طلبات جديدة حاليًا
          </Body>
          {store.pauseReason ? (
            <Body color="muted">{store.pauseReason}</Body>
          ) : null}
        </Stack>
      ) : store.scheduleEnabled && !store.openNow ? (
        <Stack
          background="warningSurface"
          radius="card"
          padding="lg"
          gap="xs"
          borderWidth={1}
          borderColor="border"
        >
          <Body role="alert" color="warning" emphasis="strong">
            المتجر خارج ساعات العمل المحددة حاليًا
          </Body>
          <NextOpening instant={store.nextOpeningAt} />
        </Stack>
      ) : null}
      <Stack flexDirection={wide ? "row" : "column"} gap="lg">
        <Stack {...(wide ? { flex: 1 } : {})} gap="md">
          {initialQuery || initialMeasuredItem ? measuredOffers : null}
          {!categoriesOpen ? (
            <StoreCategoryNavigation
              collection={collection}
              categoryId={categoryId}
              categories={productCategories}
              imageUri={api.categoryIconImageUri}
              onCollection={selectCollection}
              onCategory={(id) => void selectCategory(id)}
            />
          ) : null}
          {query ? (
            <Row gap="sm" alignItems="center" flexWrap="wrap">
              <Body role="status" color="muted">
                {currentSearch &&
                measuredSearch.current &&
                !measuredSearch.current.loading &&
                !measuredSearch.current.failed
                  ? `النتائج المعروضة ${results.count + measuredSearch.current.rows.length}`
                  : "البحث في المنتجات"}
              </Body>
              <Button compact variant="secondary" onPress={() => setSearchOpen(true)}>
                تعديل البحث
              </Button>
              <Button compact variant="secondary" onPress={() => search("")}>
                مسح بحث المنتجات
              </Button>
            </Row>
          ) : null}
          {categoryRead.error && !categoriesOpen ? (
            <Button compact variant="secondary" onPress={categoryRead.retry}>
              إعادة تحميل التصنيفات
            </Button>
          ) : null}
          {collection === "popular" ? (
            <Body color="muted" size="caption">
              حسب عدد الطلبات المكتملة خلال آخر 30 يومًا.
            </Body>
          ) : collection === "newest" ? (
            <Body color="muted" size="caption">
              أحدث المنتجات المضافة في هذا المتجر.
            </Body>
          ) : collection === "discounted" ? (
            <Body color="muted" size="caption">
              منتجات مشمولة بحملات تخفيض نشطة. يُحتسب الخصم النهائي عند مراجعة
              الطلب.
            </Body>
          ) : null}
          {collection !== "all" || categoryId !== null ? (
            <View
              style={{
                flexDirection: "row",
                alignItems: "center",
                backgroundColor: theme.tint,
                borderRadius: 18,
                paddingHorizontal: 14,
                paddingVertical: 10,
                gap: 12,
                minHeight: 54,
              }}
            >
              <View
                style={{
                  width: 38,
                  height: 38,
                  borderRadius: radii.pill,
                  backgroundColor:
                    collection === "favorites"
                      ? theme.favoriteSurface
                      : collection === "popular"
                        ? theme.popularSurface
                        : theme.infoSurface,
                  alignItems: "center",
                  justifyContent: "center",
                }}
              >
                {collection === "favorites" ? (
                  <MaterialCommunityIcons
                    name="heart"
                    size={21}
                    color={theme.favoriteAccent}
                  />
                ) : collection === "popular" ? (
                  <MaterialCommunityIcons
                    name="fire"
                    size={22}
                    color={theme.popularAccent}
                  />
                ) : (
                  <Feather name="grid" size={19} color={theme.brand} />
                )}
              </View>
              <SectionTitle>{sectionTitle}</SectionTitle>
            </View>
          ) : null}
          {categoriesOpen ? (
            <Stack gap="sm">
              {categoriesBusy || categoryRead.loading ? (
                <Body role="status" color="muted">
                  جارٍ تحميل التصنيفات…
                </Body>
              ) : categoriesFailed || categoryRead.error ? (
                <Stack gap="xs">
                  <Body role="alert" color="warning">
                    تعذر تحميل التصنيفات.
                  </Body>
                  <Button
                    variant="secondary"
                    onPress={() => {
                      categoryRead.retry();
                      if (categoriesFailed) void openCategories();
                    }}
                  >
                    إعادة تحميل التصنيفات
                  </Button>
                </Stack>
              ) : (
                <Row gap="xs" flexWrap="wrap">
                  <Button
                    compact
                    selected={categoryId === null}
                    variant={categoryId === null ? "tonal" : "ghost"}
                    onPress={() => selectCategory(null)}
                  >
                    كل المنتجات
                  </Button>
                  {productCategories.map(({ category: c, path }) => (
                    <Button
                      key={c.id}
                      compact
                      selected={categoryId === c.id}
                      variant={categoryId === c.id ? "tonal" : "ghost"}
                      onPress={() => selectCategory(c.id)}
                    >
                      {path}
                    </Button>
                  ))}
                </Row>
              )}
            </Stack>
          ) : null}
          {categoryId !== null && !categoriesOpen ? (
            <Button compact variant="secondary" onPress={() => selectCategory(null)}>
              مسح تصنيف المنتجات
            </Button>
          ) : null}
          {orderOpen ? (
            <Row gap="xs" flexWrap="wrap">
              {(
                [
                  ["original", "الترتيب الأصلي"],
                  ["name", "حسب الاسم"],
                  ["price", "الأقل سعرًا لكل عملة"],
                  ["comparison", "سعر المقارنة حسب الوحدة والعملة"],
                ] as const
              ).map(([value, label]) => (
                <Button
                  key={value}
                  compact
                  selected={order === value}
                  variant={order === value ? "tonal" : "ghost"}
                  onPress={() => {
                    void changeOrder(value);
                  }}
                >
                  {label}
                </Button>
              ))}
            </Row>
          ) : null}
          {offerFavorites.failed ? (
            <Row alignItems="center" gap="sm" flexWrap="wrap">
              <Body role="alert" color="warning">
                لم تتأكد حالة مفضلة المنتجات.
              </Body>
              <Button variant="secondary" onPress={offerFavorites.retry}>
                تحديث مفضلة المنتجات
              </Button>
            </Row>
          ) : null}
          {collection !== "all" && collectionRead.failed ? (
            <Stack gap="xs">
              <Body role="alert" color="warning">
                تعذر تحميل قائمة المنتجات.
              </Body>
              <Button
                variant="secondary"
                onPress={() =>
                  void (collectionRead.more
                    ? collectionRead.loadMore()
                    : collectionRead.retry())
                }
              >
                إعادة تحميل القائمة
              </Button>
            </Stack>
          ) : null}
          {collection !== "all" && collectionRead.loading ? (
            <Body role="status" color="muted">
              جارٍ تحميل القائمة…
            </Body>
          ) : normalizedQuery && failedSearch ? (
            <Stack background="surface" radius="card" padding="lg">
              <Body role="alert" color="warning">
                تعذر البحث حاليًا.
              </Body>
              <Button variant="secondary" onPress={retrySearch}>
                إعادة البحث
              </Button>
            </Stack>
          ) : normalizedQuery && !currentSearch ? (
            <Body role="status" color="muted">
              جارٍ البحث…
            </Body>
          ) : !results.count &&
            !collectionRead.measured.length &&
            (!normalizedQuery ||
              (measuredSearch.current?.failed === false &&
                !measuredSearch.current.loading &&
                !measuredSearch.current.rows.length)) ? (
            <View style={{ paddingVertical: 20, alignItems: "center" }}>
              <Body role="status" color="text" align="center">
                {collection === "favorites"
                  ? "لا يوجد منتجات في هذا التصنيف"
                  : collection === "popular"
                    ? "لا توجد منتجات متاحة لها طلبات مكتملة خلال آخر 30 يومًا."
                    : collection === "newest"
                      ? "لا توجد منتجات جديدة متاحة حاليًا."
                      : collection === "discounted"
                        ? "لا توجد منتجات مخفضة حاليًا في هذا المتجر."
                        : offers.length
                          ? "لا توجد منتجات مطابقة للبحث."
                          : "لا توجد منتجات متاحة حاليًا."}
              </Body>
            </View>
          ) : null}
          {normalizedQuery && collection === "all"
            ? measuredSearchResults
            : null}
          {collectionRead.measured.length ? (
            <Stack testID="smart-measured-collection" gap="sm">
              <Body emphasis="strong">عروض بالقياس</Body>
              {collectionRead.measured.map((offer) => (
                <Stack key={offer.itemId} gap="xs">
                  <Button
                    variant="secondary"
                    onPress={() =>
                      selectComplement({ kind: "measured", offer })
                    }
                  >
                    {offer.title} ·{" "}
                    {formatMoney(offer.rateMinor, offer.currency)} لكل{" "}
                    {offer.basisBase} {offer.baseUnit}
                  </Button>
                  {(() => {
                    const discount = collectionRead.discounts[offer.itemId];
                    return discount ? (
                      <Body size="caption" color="muted">
                        {`تخفيض تقديري لكل وحدة تسعير: ${formatMoney(discount.estimatedDiscountMinor, offer.currency)} · ${discount.campaignTitle}`}
                      </Body>
                    ) : null;
                  })()}
                </Stack>
              ))}
            </Stack>
          ) : null}
          <StorefrontOfferGrid>
            {results.items.map((item) => (
              <View key={item.id} style={{ gap: 12 }}>
                <OfferCard
                  storefront
                  single={results.items.length === 1}
                  item={item}
                  imageUri={
                    images.find((image) => image.itemId === item.id)?.uri
                  }
                  line={cart[item.id]}
                  issue={review.errors[item.id]}
                  favorite={offerFavorites.saved?.has(item.id)}
                  favoriteBusy={
                    !!session &&
                    !!scope &&
                    (!offerFavorites.saved || offerFavorites.isPending(item.id))
                  }
                  onFavorite={() => void toggleFavorite(item.id)}
                  busy={busy}
                  locked={shoppingLocked}
                  limitReached={!cart[item.id] && review.lines.length >= 50}
                  onOptions={
                    item.hasOptions
                      ? () => {
                          setFromSearch(false);
                          setFailedModalImage(undefined);
                          setImageExpanded(false);
                          setOptionsMode(true);
                          setInspectedId(item.id);
                        }
                      : undefined
                  }
                  onChange={(delta) => onChange(item, delta)}
                  onEdit={(raw) => onEdit(item, raw)}
                  onReview={() => onReview(item)}
                  onRemove={() => onRemove(item.id)}
                  onInspect={() => {
                    setFromSearch(false);
                    setFailedModalImage(undefined);
                    setImageExpanded(false);
                    setOptionsMode(false);
                    setInspectedId(item.id);
                  }}
                />
                {(() => {
                  const discount = collectionRead.discounts[item.id];
                  if (!discount) return null;
                  return (
                    <Row gap="xs" alignItems="center" flexWrap="wrap">
                      <Body
                        size="caption"
                        color="accent"
                        background="tint"
                        radius="small"
                        padding="xs"
                        emphasis="strong"
                      >
                        {`تخفيض تقديري: ${formatMoney(discount.estimatedDiscountMinor, item.currency)} · ${discount.campaignTitle}`}
                      </Body>
                      <Body size="caption" color="muted">
                        {`السعر التقديري: ${formatMoney(discount.estimatedPriceMinor, item.currency)}`}
                      </Body>
                    </Row>
                  );
                })()}
                {initialQuantity &&
                initialQuery === normalizedQuery &&
                currentSearch
                  ? (() => {
                      const line = cart[item.id];
                      const existing = line ? draftQuantity(line) : 0;
                      const canAdd =
                        existing !== null &&
                        existing + initialQuantity <= 10000 &&
                        (!line
                          ? review.lines.length < 50
                          : sameOffer(line, item) && !review.errors[item.id]);
                      return (
                        <Stack gap="xs">
                          <Body color="muted">
                            الكمية التي قارنتها · {initialQuantity}
                          </Body>
                          <Button
                            variant="secondary"
                            disabled={busy || shoppingLocked || !canAdd}
                            onPress={() => {
                              if (canAdd) onChange(item, initialQuantity);
                            }}
                          >
                            إضافة الكمية المقارنة إلى السلة
                          </Button>
                          {!canAdd ? (
                            <Body color="warning">
                              راجع كمية السلة قبل الإضافة.
                            </Body>
                          ) : null}
                        </Stack>
                      );
                    })()
                  : null}
              </View>
            ))}
          </StorefrontOfferGrid>
          {pageFailure ? (
            <Stack gap="xs">
              <Body role="alert" color="warning">
                تعذر تحديث المنتجات.
              </Body>
              <Button
                variant="secondary"
                disabled={pageBusy}
                onPress={() => {
                  if (pageFailure.kind === "next") void nextPage();
                  else if (pageFailure.kind === "order")
                    void changeOrder(pageFailure.value);
                  else void selectCategory(pageFailure.id);
                }}
              >
                إعادة المحاولة
              </Button>
            </Stack>
          ) : null}
          {results.pages > 1 ||
          (collection === "all"
            ? !normalizedQuery && !complete
            : collectionRead.more) ? (
            <Row gap="sm" alignItems="center" flexWrap="wrap">
              <Button
                compact
                variant="secondary"
                disabled={results.page === 0}
                onPress={() => setRequestedPage(results.page - 1)}
              >
                الصفحة السابقة للمنتجات
              </Button>
              <Body role="status">
                صفحة {results.page + 1}
                {complete || normalizedQuery ? ` من ${results.pages}` : ""}
              </Body>
              <Button
                compact
                variant="secondary"
                disabled={
                  pageBusy ||
                  collectionRead.loading ||
                  (collection === "all"
                    ? (complete || !!normalizedQuery) &&
                      results.page + 1 >= results.pages
                    : !collectionRead.more && results.page + 1 >= results.pages)
                }
                onPress={() => void nextPage()}
              >
                الصفحة التالية للمنتجات
              </Button>
            </Row>
          ) : null}
          <StoreSections
            appearance={storeAppearance}
            content={{
              campaigns: (
                <StoreMarketingCampaigns api={api} storeId={store.id} />
              ),
              bundles: (
                <StoreBundles
                  api={api}
                  storeId={store.id}
                  disabled={busy || shoppingLocked}
                  onAdd={onAddBundle}
                />
              ),
            }}
          />
          {!initialQuery &&
          !initialMeasuredItem &&
          collectionRead.measured.length
            ? measuredOffers
            : null}
        </Stack>
        {wide ? (
          <View style={{ width: 360 }}>
            {cartPanel ?? (
              <Stack
                background="surface"
                radius="card"
                borderWidth={1}
                borderColor="border"
                padding="lg"
                gap="sm"
              >
                <SectionTitle>سلة المتجر</SectionTitle>
                <Body color="muted">
                  أضف المنتجات لتظهر هنا وتتمكن من مراجعة طلبك.
                </Body>
              </Stack>
            )}
          </View>
        ) : null}
      </Stack>
      {invoiceOpen ? (
        <Modal
          accessibilityLabel="فاتورة المتجر"
          visible
          transparent
          animationType="fade"
          onRequestClose={() => setInvoiceOpen(false)}
        >
          <View
            accessibilityViewIsModal
            style={{
              flex: 1,
              justifyContent: "center",
              alignItems: "center",
              padding: detailSheet ? 0 : 16,
              backgroundColor: theme.overlay,
            }}
          >
            <Pressable
              accessible={false}
              style={StyleSheet.absoluteFill}
              onPress={() => setInvoiceOpen(false)}
            />
            <SafeAreaView
              edges={detailSheet ? ["top", "bottom"] : []}
              style={{
                width: "100%",
                maxWidth: detailSheet ? undefined : 560,
                flex: detailSheet ? 1 : undefined,
                backgroundColor: theme.surface,
              }}
            >
              <InvoiceFooterContext.Provider value={setInvoiceAction}>
                <ScrollView
                  style={{
                    width: "100%",
                    flex: detailSheet ? 1 : undefined,
                    maxHeight: detailSheet ? "100%" : "90%",
                  }}
                  contentContainerStyle={{ paddingVertical: 8 }}
                >
                  <Stack padding="sm" gap="sm">
                    <Row
                      alignItems="center"
                      justifyContent="space-between"
                      gap="sm"
                    >
                      <SectionTitle>
                        {cartPanel ? "تأكيد الطلب" : "فاتورة المتجر"}
                      </SectionTitle>
                      <Button
                        compact
                        variant="ghost"
                        onPress={() => setInvoiceOpen(false)}
                      >
                        إغلاق الفاتورة
                      </Button>
                    </Row>
                    {cartPanel ?? (
                      <>
                        <SectionTitle>سلة المتجر</SectionTitle>
                        <Body color="muted">
                          السلة فارغة. أضف منتجًا لمراجعة فاتورتك.
                        </Body>
                      </>
                    )}
                    {!cartPanel&&session ? (
                      <StoreCouponRecipient
                        key={`coupon-recipient:${String(scope)}:${store.id}`}
                        api={api}
                        session={session}
                        storeId={store.id}
                      />
                    ) : null}
                    <Stack alignItems="flex-start">
                      <Button
                        variant="ghost" compact
                        onPress={() => {
                          setInvoiceOpen(false);
                          router.push({ pathname: "/", params: { cart: "1" } });
                        }}
                      >
                        كل السلات
                      </Button>
                    </Stack>
                  </Stack>
                </ScrollView>
                <InvoiceFooter action={invoiceAction} />
              </InvoiceFooterContext.Provider>
            </SafeAreaView>
          </View>
        </Modal>
      ) : null}
      {measuredComplement !== null ? (
        <Modal
          visible
          transparent
          animationType="fade"
          onRequestClose={() => setMeasuredComplement(null)}
        >
          <View
            accessibilityViewIsModal
            role="dialog"
            accessibilityLabel="تفاصيل العرض بالقياس"
            style={{
              flex: 1,
              justifyContent: "center",
              alignItems: "center",
              padding: spacing.lg,
              backgroundColor: theme.overlay,
            }}
          >
            <SafeAreaView
              edges={[]}
              style={{
                width: "100%",
                maxWidth: 520,
                maxHeight: "90%",
                backgroundColor: theme.surface,
                borderRadius: radii.card,
                overflow: "hidden",
              }}
            >
              <ScrollView contentContainerStyle={{ padding: spacing.lg }}>
                <Button
                  variant="ghost"
                  onPress={() => setMeasuredComplement(null)}
                >
                  إغلاق التفاصيل
                </Button>
                <MeasuredOffers
                  session={session}
                  discountRevision={discountRevision}
                  key={measuredComplement}
                  scope={scope}
                  renderInquiry={renderInquiry}
                  policies={policies}
                  api={api}
                  store={store}
                  initialItem={measuredComplement}
                  busy={busy || locked}
                  canCheckout={canCheckout && !shoppingLocked}
                  signedIn={signedIn}
                  onSubmit={onMeasuredCheckout}
                  onRecover={onMeasuredRecovery}
                  onComplement={selectComplement}
                />
              </ScrollView>
            </SafeAreaView>
          </View>
        </Modal>
      ) : null}
      {searchOpen || inspectedOffer ? (
        <Modal
          visible
          transparent
          animationType="fade"
          onRequestClose={closeProductDialog}
        >
          <View
            accessibilityViewIsModal
            accessibilityRole="dialog"
            accessibilityLabel={
              searchOpen
                ? "بحث منتجات المتجر"
                : optionsMode
                  ? "الخيارات المتاحة"
                  : "تفاصيل المنتج"
            }
            style={{
              flex: 1,
              justifyContent: detailSheet ? "flex-end" : "center",
              alignItems: "center",
              padding: detailSheet ? 0 : spacing.lg,
              backgroundColor: theme.overlay,
            }}
          >
            <Pressable
              accessible={false}
              style={StyleSheet.absoluteFill}
              onPress={closeProductDialog}
            />
            <SafeAreaView
              edges={detailSheet ? ["bottom"] : []}
              testID={
                searchOpen ? "store-product-search" : "store-offer-details"
              }
              style={{
                width: "100%",
                maxWidth: 520,
                maxHeight: "90%",
                overflow: "hidden",
                backgroundColor: theme.surface,
                borderRadius: detailSheet ? radii.none : radii.card,
                borderTopLeftRadius: radii.card,
                borderTopRightRadius: radii.card,
              }}
            >
              {searchOpen ? (
                <StoreProductSearch
                  api={api}
                  query={query}
                  rows={currentSearch?.rows}
                  failed={failedSearch}
                  measuredResults={measuredSearchResults}
                  noMatches={
                    !!measuredSearch.current &&
                    !measuredSearch.current.loading &&
                    !measuredSearch.current.failed &&
                    !measuredSearch.current.rows.length
                  }
                  onChange={(value) => {
                    search(value);
                    setCategoryId(null);
                  }}
                  onRetry={retrySearch}
                  onClose={closeProductDialog}
                  onSelect={(offer) => {
                    setSearchOpen(false);
                    setFromSearch(true);
                    setFailedModalImage(undefined);
                    setImageExpanded(false);
                    setOptionsMode(!!offer.hasOptions);
                    setInspectedId(offer.id);
                  }}
                />
              ) : inspectedOffer ? (
                <>
                  <Row
                    alignItems="center"
                    justifyContent="space-between"
                    gap="sm"
                    padding="md"
                    borderTopWidth={0}
                  >
                    <SectionTitle>
                      {optionsMode ? "الخيارات المتاحة" : "تفاصيل المنتج"}
                    </SectionTitle>
                    <Row gap="xs" flexWrap="wrap">
                      {fromSearch ? (
                        <Button
                          compact
                          variant="secondary"
                          onPress={() => {
                            setInspectedId(null);
                            setFromSearch(false);
                            setSearchOpen(true);
                          }}
                        >
                          العودة إلى البحث
                        </Button>
                      ) : null}
                      <Button
                        compact
                        variant="ghost"
                        onPress={closeProductDialog}
                      >
                        {optionsMode ? "إغلاق الخيارات" : "إغلاق التفاصيل"}
                      </Button>
                    </Row>
                  </Row>
                  <ScrollView contentContainerStyle={{ padding: spacing.lg }}>
                    <Stack gap="md">
                      {optionsMode ? null : (
                        <>
                          <Stack gap="md">
                            {inspectedUri &&
                            failedModalImage !== inspectedUri ? (
                              <Pressable
                                accessibilityRole="button"
                                accessibilityLabel={
                                  imageExpanded
                                    ? "تصغير صورة المنتج"
                                    : "تكبير صورة المنتج"
                                }
                                onPress={() => setImageExpanded((v) => !v)}
                                style={{
                                  width: "100%",
                                  aspectRatio: imageExpanded ? 1 : 1.8,
                                  maxHeight: 420,
                                  borderRadius: radii.medium,
                                  overflow: "hidden",
                                  backgroundColor: theme.tint,
                                }}
                              >
                                <ExpoImage
                                  source={{ uri: inspectedUri }}
                                  accessibilityLabel={inspectedOffer.title}
                                  onError={() =>
                                    setFailedModalImage(inspectedUri)
                                  }
                                  contentFit={
                                    imageExpanded ? "contain" : "cover"
                                  }
                                  cachePolicy="none"
                                  style={{ width: "100%", height: "100%" }}
                                />
                              </Pressable>
                            ) : (
                              <View
                                style={{
                                  width: 72,
                                  height: 72,
                                  borderRadius: radii.medium,
                                  backgroundColor: theme.tint,
                                  alignItems: "center",
                                  justifyContent: "center",
                                }}
                              >
                                <Feather
                                  name="package"
                                  size={30}
                                  color={theme.accent}
                                />
                              </View>
                            )}
                            <Stack flex={1} gap="xs">
                              <SectionTitle>
                                {offerDisplayTitle(inspectedOffer)}
                              </SectionTitle>
                              {inspectedOffer.content?.nameEn ? (
                                <Body color="muted">
                                  {inspectedOffer.content.nameEn}
                                </Body>
                              ) : null}
                              {inspectedOffer.content?.descriptionAr ? (
                                <Body>
                                  {inspectedOffer.content.descriptionAr}
                                </Body>
                              ) : null}
                              {inspectedOffer.content?.descriptionEn ? (
                                <Body>
                                  {inspectedOffer.content.descriptionEn}
                                </Body>
                              ) : null}
                              <Body color="muted">{inspectedOffer.unit}</Body>
                              <Body emphasis="strong" color="accent">
                                {formatMoney(
                                  inspectedOffer.priceMinor,
                                  inspectedOffer.currency,
                                )}
                              </Body>
                              {inspectedOffer.comparisonPrice ? (
                                <Body color="muted">
                                  {formatComparisonPrice(
                                    inspectedOffer.comparisonPrice,
                                    inspectedOffer.currency,
                                  )}
                                </Body>
                              ) : null}
                            </Stack>
                          </Stack>
                          <ProductRatingSummary
                            key={inspectedOffer.id}
                            client={api}
                            id={inspectedOffer.id}
                          />
                          {allergenRead.detail?.kind === "fixed" ? (
                            <AllergenDisclosure
                              declaration={allergenRead.detail.declaration}
                            />
                          ) : allergenRead.detail ? (
                            <Body role="alert" color="warning">
                              تغيّر نوع العرض. أغلق التفاصيل وافتح العرض الحالي.
                            </Body>
                          ) : (
                            <AllergenReadStatus
                              failed={allergenRead.failed}
                              retry={allergenRead.retry}
                            />
                          )}
                          <Row gap="sm" flexWrap="wrap">
                            <StoreShare
                              key={inspectedOffer.id}
                              storeId={store.id}
                              itemId={inspectedOffer.id}
                            />
                            <Button
                              compact
                              variant="secondary"
                              disabled={
                                !!session &&
                                !!scope &&
                                (!offerFavorites.saved ||
                                  offerFavorites.isPending(inspectedOffer.id))
                              }
                              onPress={() =>
                                void toggleFavorite(inspectedOffer.id)
                              }
                            >
                              {offerFavorites.saved?.has(inspectedOffer.id)
                                ? "إزالة من المفضلة"
                                : "حفظ في المفضلة"}
                            </Button>
                          </Row>
                          <StoreInquiry
                            client={api}
                            session={session}
                            storeId={store.id}
                            itemId={inspectedOffer.id}
                            itemTitle={inspectedOffer.title}
                            onSignIn={() =>
                              router.push({
                                pathname: "/",
                                params: { account: "1" },
                              })
                            }
                          />
                          <ProductReportButton
                            storeId={store.id}
                            offerId={inspectedOffer.id}
                          />
                          <OfferComplements
                            key={inspectedOffer.id}
                            api={api}
                            storeId={store.id}
                            itemId={inspectedOffer.id}
                            onSelect={selectComplement}
                          />
                          <OfferAlertControl
                            key={`${String(scope)}:${inspectedOffer.id}`}
                            client={api}
                            session={session}
                            scope={scope}
                            storeId={store.id}
                            itemId={inspectedOffer.id}
                          />
                        </>
                      )}
                      <StoreProductOptions
                        key={inspectedOffer.id}
                        api={api}
                        storeId={store.id}
                        anchor={inspectedOffer}
                        selectionSheet={optionsMode}
                        cart={cart}
                        busy={busy}
                        locked={shoppingLocked}
                        onChange={onChange}
                        onReview={onReview}
                        onRemove={onRemove}
                      />
                    </Stack>
                  </ScrollView>
                </>
              ) : null}
            </SafeAreaView>
          </View>
        </Modal>
      ) : null}
    </Stack>
  );
}
