import {
  type ProductClient,
  ServiceError,
  type Session,
  type StoreOfferFollow,
} from "@bthwani/api-client";
import { Body, Button, Stack } from "@bthwani/ui/components";
import { useDesignTheme } from "@bthwani/ui/theme";
import Feather from "@expo/vector-icons/Feather";
import { router } from "expo-router";
import { useEffect, useRef, useState } from "react";
import { Pressable } from "react-native";

export function StoreOfferFollowControl({
  client,
  session,
  storeId,
  hero = false,
}: {
  client: ProductClient;
  session?: Session;
  storeId: number;
  hero?: boolean;
}) {
  const theme = useDesignTheme();
  const [state, setState] = useState<StoreOfferFollow>();
  const [attempt, setAttempt] = useState(0);
  const [failed, setFailed] = useState<"read" | "limit" | undefined>();
  const [pending, setPending] = useState(false);
  const writing = useRef(false);
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);
  // biome-ignore lint/correctness/useExhaustiveDependencies: Retry explicitly reloads consent.
  useEffect(() => {
    let live = true;
    setState(undefined);
    setFailed(undefined);
    if (session)
      void client.storeOfferFollow(session, storeId).then(
        (v) => {
          if (live) setState(v);
        },
        () => {
          if (live) setFailed("read");
        },
      );
    return () => {
      live = false;
    };
  }, [client, session, storeId, attempt]);
  async function change() {
    if (!session || !state || writing.current) return;
    writing.current = true;
    setPending(true);
    setFailed(undefined);
    try {
      const result = await client.setStoreOfferFollow(
        session,
        storeId,
        !state.following,
      );
      if (mounted.current) setState(result);
    } catch (error) {
      if (mounted.current) {
        setState(undefined);
        setFailed(
          error instanceof ServiceError && error.status === 409
            ? "limit"
            : "read",
        );
      }
    } finally {
      writing.current = false;
      if (mounted.current) setPending(false);
    }
  }
  return (
    <Stack gap="xs">
      {!session ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel="تسجيل الدخول لمتابعة عروض المتجر"
          onPress={() =>
            router.push({ pathname: "/", params: { account: "1" } })
          }
          style={{
            width: hero ? 38 : 40,
            height: hero ? 38 : 40,
            borderRadius: 20,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: hero ? theme.onBrandOverlay : theme.tint,
          }}
        >
          <Feather
            name="bell"
            size={hero ? 18 : 19}
            color={hero ? theme.onBrand : theme.accent}
          />
        </Pressable>
      ) : state && (state.marketingEnabled || state.following) ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={
            pending
              ? "جارٍ حفظ متابعة العروض"
              : state.following
                ? "إيقاف متابعة عروض المتجر"
                : "متابعة عروض المتجر"
          }
          accessibilityState={{ selected: state.following, disabled: pending }}
          disabled={pending}
          onPress={() => void change()}
          style={{
            width: hero ? 38 : 40,
            height: hero ? 38 : 40,
            borderRadius: 20,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: hero
              ? state.following
                ? theme.storeAccent
                : theme.onBrandOverlay
              : state.following
                ? theme.tint
                : "transparent",
          }}
        >
          <Feather
            name={state.following ? "bell" : "bell-off"}
            size={hero ? 18 : 19}
            color={hero ? theme.onBrand : theme.accent}
          />
        </Pressable>
      ) : null}
      {state && !state.marketingEnabled ? (
        <>
          <Body color="muted">
            تنبيهات المتاجر التسويقية متوقفة في تفضيلاتك.
          </Body>
          <Button
            variant="ghost"
            onPress={() =>
              router.push({
                pathname: "/",
                params: { account: "1", accountSection: "offerAlerts" },
              })
            }
          >
            تفضيلات الإشعارات
          </Button>
        </>
      ) : null}
      {session && !state && !failed ? (
        <Body role="status" color="muted">
          جارٍ التحقق من المتابعة…
        </Body>
      ) : null}
      {failed ? (
        <>
          <Body role="alert" color="warning">
            {failed === "limit"
              ? "تعذر بدء المتابعة. يمكنك متابعة ١٠٠ متجر كحد أقصى. راجع المتاجر المتابَعة وتفضيلات الإشعارات."
              : "تعذر تأكيد المتابعة. تحقق من الحالة المحفوظة."}
          </Body>
          <Button variant="secondary" onPress={() => setAttempt((v) => v + 1)}>
            تحديث حالة المتابعة
          </Button>
        </>
      ) : null}
    </Stack>
  );
}
