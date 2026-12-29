import { useEffect, useRef, useState } from "react";
import type { Offer, VariableOffer, Session, SmartCollectionDiscount, productClient } from "@bthwani/api-client";

export type {StoreOfferCollection} from "@bthwani/ui/storefront-categories";
import type {StoreOfferCollection} from "@bthwani/ui/storefront-categories";

export function useStoreOfferCollection(
  api: ReturnType<typeof productClient>,
  store: number,
  session: Session | undefined,
  scope: string | undefined,
  collection: StoreOfferCollection,
) {
  const [attempt, setAttempt] = useState(0);
  const key =
    collection === "all" ? undefined : `${store}:${collection}:${scope ?? ""}`;
  const [read, setRead] = useState<{
    key: string;
    rows: Offer[];
    measured: VariableOffer[];
    discounts: Record<number, SmartCollectionDiscount>;
    before?: number;
    more: boolean;
    failed: boolean;
  }>();
  const [busy, setBusy] = useState(false);
  const generation = useRef(0);
  const inFlight = useRef(false);
  async function lookup(ids: number[]) {
    if (!ids.length) return [];
    const offers = await api.catalogueLookup(store, ids);
    const byId = new Map(offers.map((item) => [item.id, item]));
    return ids.flatMap((id) => {
      const item = byId.get(id);
      return item ? [item] : [];
    });
  }
  // biome-ignore lint/correctness/useExhaustiveDependencies: key identifies the requested collection and attempt requests a fresh read.
  useEffect(() => {
    const current = ++generation.current;
    inFlight.current = false;
    setRead(undefined);
    setBusy(!!key);
    if (!key) return;
    inFlight.current = true;
    async function load() {
      try {
        if (collection === "newest" || collection === "discounted") {
          const smart = await api.getStoreSmartCollection(store, collection, 24);
          const rows: Offer[] = [];
          const measured: VariableOffer[] = [];
          for (const {entry} of smart.items) {
            if (entry.kind === "fixed") rows.push(entry.offer);
            else measured.push(entry.offer);
          }
          const discounts: Record<number, SmartCollectionDiscount> = {};
          for (const item of smart.items) {
            if (item.discount) discounts[item.entry.kind === "fixed" ? item.entry.offer.id : item.entry.offer.itemId] = item.discount;
          }
          if (current === generation.current && key)
            setRead({ key, rows, measured, discounts, more: false, failed: false });
          return;
        }
        let ids: number[],
          before: number | undefined,
          more = false;
        if (collection === "favorites" && session) {
          const page = await api.favoriteOffers(session, undefined, store);
          ids = page.items.map((item) => item.itemId);
          more = page.more;
          before = page.items.at(-1)?.itemId;
        } else if (collection === "popular")
          ids = await api.popularStoreOffers(store);
        else throw new Error("Authentication required");
        const rows = await lookup(ids);
        if (current === generation.current && key)
          setRead({ key, rows, measured: [], discounts: {}, before, more, failed: false });
      } catch {
        if (current === generation.current && key)
          setRead({ key, rows: [], measured: [], discounts: {}, more: false, failed: true });
      } finally {
        if (current === generation.current) {
          inFlight.current = false;
          setBusy(false);
        }
      }
    }
    void load();
    return () => {
      generation.current++;
    };
  }, [api, store, session, key, collection, attempt]);
  const current = read?.key === key ? read : undefined;
  async function more() {
    if (
      !key ||
      !session ||
      collection !== "favorites" ||
      !current?.more ||
      !current.before ||
      inFlight.current
    )
      return;
    const seq = generation.current;
    inFlight.current = true;
    setBusy(true);
    try {
      const page = await api.favoriteOffers(session, current.before, store);
      const rows = await lookup(page.items.map((item) => item.itemId));
      if (seq === generation.current)
        setRead((previous) =>
          previous?.key === key
            ? {
                key,
                rows: [...previous.rows, ...rows],
                measured: previous.measured,
                discounts: previous.discounts,
                before: page.items.at(-1)?.itemId,
                more: page.more,
                failed: false,
              }
            : previous,
        );
    } catch {
      if (seq === generation.current)
        setRead((previous) =>
          previous?.key === key ? { ...previous, failed: true } : previous,
        );
    } finally {
      if (seq === generation.current) {
        inFlight.current = false;
        setBusy(false);
      }
    }
  }
  return {
    rows: current?.rows ?? [],
    measured: current?.measured ?? [],
    discounts: current?.discounts ?? {},
    more: current?.more ?? false,
    failed: current?.failed ?? false,
    loading: !!key && (!current || busy),
    loadMore: more,
    retry: () => setAttempt((n) => n + 1),
  };
}
