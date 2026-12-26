import { useEffect, useRef, useState } from "react";
import type {
  FavoriteOfferPage,
  Session,
  productClient,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  SkeletonCard,
  Stack,
} from "@bthwani/ui-expo/components";

type Client = ReturnType<typeof productClient>;

export function useOfferFavorites(
  client: Client,
  session: Session | undefined,
  scope: string | undefined,
  ids: number[],
) {
  const idsKey = ids.join(",");
  const key = scope && session && idsKey ? `${scope}:${idsKey}` : undefined;
  const [read, setRead] = useState<{
    key: string;
    saved: Set<number> | null;
  }>();
  const [attempt, setAttempt] = useState(0);
  const [pending, setPending] = useState<ReadonlySet<string>>(() => new Set());
  const writing = useRef(new Set<string>());
  // biome-ignore lint/correctness/useExhaustiveDependencies: attempt explicitly requests a fresh read.
  useEffect(() => {
    if (!key || !session) return;
    let live = true;
    const selected = idsKey.split(",").map(Number);
    void client.favoriteOfferPageStatus(session, selected).then(
      (saved) => {
        if (live) setRead({ key, saved });
      },
      () => {
        if (live) setRead({ key, saved: null });
      },
    );
    return () => {
      live = false;
    };
  }, [client, session, key, idsKey, attempt]);
  const current = read && read.key === key ? read.saved : undefined;
  async function toggle(id: number) {
    if (!key || !session || !current) return false;
    const operation = `${scope}:${id}`;
    if (writing.current.has(operation)) return false;
    writing.current.add(operation);
    setPending(new Set(writing.current));
    try {
      const next = await client.setFavoriteOffer(session, id, !current.has(id));
      setRead((previous) => {
        if (previous?.key !== key || !previous.saved) return previous;
        const saved = new Set(previous.saved);
        if (next.saved) saved.add(id);
        else saved.delete(id);
        return { key, saved };
      });
      return true;
    } catch {
      setRead((previous) =>
        previous?.key === key ? { key, saved: null } : previous,
      );
      return false;
    } finally {
      writing.current.delete(operation);
      setPending(new Set(writing.current));
    }
  }
  return {
    saved: current,
    failed: current === null,
    retry: () => setAttempt((n) => n + 1),
    toggle,
    isPending: (id: number) => pending.has(`${scope}:${id}`),
  };
}

export function FavoriteOffers({
  client,
  session,
  onOpen,
}: {
  client: Client;
  session: Session;
  onOpen: (store: number, item: number) => void;
}) {
  const [page, setPage] = useState<FavoriteOfferPage>();
  const [before, setBefore] = useState<number>();
  const [back, setBack] = useState<(number | undefined)[]>([]);
  const [attempt, setAttempt] = useState(0);
  const [failed, setFailed] = useState(false);
  // biome-ignore lint/correctness/useExhaustiveDependencies: attempt explicitly requests a fresh page.
  useEffect(() => {
    let live = true;
    setPage(undefined);
    setFailed(false);
    void client.favoriteOffers(session, before).then(
      (p) => {
        if (live) setPage(p);
      },
      () => {
        if (live) setFailed(true);
      },
    );
    return () => {
      live = false;
    };
  }, [client, session, before, attempt]);
  return (
    <Card gap="sm" padding="md">
      <Body emphasis="strong">المنتجات المفضلة</Body>
      {failed ? (
        <Banner tone="warning">تعذر تحميل المنتجات المفضلة.</Banner>
      ) : !page ? (
        <SkeletonCard lines={2} />
      ) : !page.items.length ? (
        <EmptyState title="لا توجد منتجات مفضلة في هذه الصفحة." />
      ) : (
        page.items.map((item) => (
          <Button
            key={item.itemId}
            variant="ghost"
            onPress={() => onOpen(item.storeId, item.itemId)}
          >
            {item.title}
          </Button>
        ))
      )}
      <Stack gap="xs">
        {back.length ? (
          <Button
            variant="ghost"
            onPress={() => {
              setBefore(back.at(-1));
              setBack((v) => v.slice(0, -1));
            }}
          >
            السابق
          </Button>
        ) : null}
        {page?.more ? (
          <Button
            variant="ghost"
            onPress={() => {
              setBack((v) => [...v, before]);
              setBefore(page.items.at(-1)?.itemId);
            }}
          >
            المزيد
          </Button>
        ) : null}
        <Button variant="ghost" onPress={() => setAttempt((n) => n + 1)}>
          تحديث المنتجات المفضلة
        </Button>
      </Stack>
    </Card>
  );
}
