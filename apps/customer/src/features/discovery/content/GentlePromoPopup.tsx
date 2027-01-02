import { useEffect, useState } from "react";
import { Platform, View } from "react-native";
import * as SecureStore from "expo-secure-store";
import type { FeaturedMarketingCampaign } from "@bthwani/api-client";
import { Body, Button, Row, Stack } from "@bthwani/ui/components";
import { useDesignTheme } from "@bthwani/ui/theme";
import { configureGentlePromoStorage, dismissGentlePromo, markGentlePromoShown, pickGentlePromo } from "./gentle-promo-state";

if (Platform.OS !== "web") {
  const options = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };
  configureGentlePromoStorage({
    read: key => SecureStore.getItem(key, options),
    write: (key, value) => SecureStore.setItem(key, value, options),
  });
}

/**
 * Decision #290: Calm, non-blocking promotional popup tied strictly to managed
 * active campaigns from promotions.public_campaigns.
 * - Instant close button with accessible Arabic label
 * - 24h dismissal cooldown per campaign (no annoying repeats)
 * - No full-screen backdrop so scrolling and navigation stay unblocked
 */
export function GentlePromoPopup({
  campaigns,
  onOpen,
}: {
  campaigns: readonly FeaturedMarketingCampaign[];
  onOpen?: (storeId: number, campaignId: number) => void;
}) {
  const theme = useDesignTheme();
  const [activeId, setActiveId] = useState<number | null>(() => pickGentlePromo(campaigns)?.id ?? null);
  const active = campaigns.find(campaign => campaign.id === activeId);
  const endsAt = active?.endsAt;
  useEffect(() => {
    if (activeId === null || !endsAt) return;
    markGentlePromoShown();
    const timer = setTimeout(() => setActiveId(null), Math.max(0, Math.min(Date.parse(endsAt) - Date.now(), 2147483647)));
    return () => clearTimeout(timer);
  }, [activeId, endsAt]);
  if (!active) return null;
  if (Date.parse(active.endsAt) <= Date.now()) return null;

  const close = () => {
    dismissGentlePromo(active.id);
    setActiveId(null);
  };

  return (
    <View
      testID="gentle-promo-popup"
      {...(Platform.OS === "web" ? { role: "region" as const, accessibilityLabel: "العرض الترويجي" } : {})}
      style={{
        alignSelf: "flex-start",
        width: "100%",
        maxWidth: 560,
        backgroundColor: theme.tint,
        borderWidth: 1,
        borderColor: theme.border,
        borderRadius: 12,
        padding: 12,
      }}
    >
      <Stack gap="xs">
        <Row justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
          <Body emphasis="strong">{active.title}</Body>
          <Button compact variant="ghost" onPress={close}>
            إغلاق العرض
          </Button>
        </Row>
        <Body color="muted">{`${active.storeName} · رمز الخصم: ${active.code}`}</Body>
        {onOpen ? (
          <Row gap="sm" flexWrap="wrap">
            <Button
              compact
              variant="tonal"
              onPress={() => {
                dismissGentlePromo(active.id);
                setActiveId(null);
                onOpen(active.storeId, active.id);
              }}
            >
              عرض التفاصيل
            </Button>
          </Row>
        ) : null}
      </Stack>
    </View>
  );
}
