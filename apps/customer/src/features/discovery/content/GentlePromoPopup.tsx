import { useState } from "react";
import { Platform, View } from "react-native";
import type { FeaturedMarketingCampaign } from "@bthwani/api-client";
import { Body, Button, Row, Stack } from "@bthwani/ui/components";
import { useDesignTheme } from "@bthwani/ui/theme";
import { dismissGentlePromo, pickGentlePromo } from "./gentle-promo-state";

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
  const [dismissTick, setDismissTick] = useState(0);
  void dismissTick;
  const active = pickGentlePromo(campaigns);
  if (!active) return null;

  const close = () => {
    dismissGentlePromo(active.id);
    setDismissTick((n) => n + 1);
  };

  return (
    <View
      testID="gentle-promo-popup"
      accessible
      accessibilityRole="summary"
      accessibilityLabel={`عرض ترويجي: ${active.title} من ${active.storeName}`}
      style={{
        backgroundColor: theme.tint,
        borderWidth: 1,
        borderColor: theme.border,
        borderRadius: 12,
        padding: 12,
        ...(Platform.OS === "web" ? ({ role: "region" } as Record<string, string>) : {}),
      }}
    >
      <Stack gap="xs">
        <Row justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
          <Body>{active.title}</Body>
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
                setDismissTick((n) => n + 1);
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
