import type {
  HandoverMethod,
  PublicStoreMedia,
  PublishedStore,
  StoreMediaKind,
} from "@bthwani/api-client";
import { Image } from "expo-image";
import { type ReactNode, useState } from "react";
import { Modal, Pressable, useWindowDimensions, View } from "react-native";
import { Badge, Body, Button, Row, Stack } from "../components/primitives";
import { localSimulation } from "../development/local-simulation";
import { useDesignTheme } from "../theme/provider";
import { StoreFulfillment } from "./storefront-fulfillment";
import { StoreMapAction } from "./storefront-map-action";

const weekdays = [
  "الأحد",
  "الاثنين",
  "الثلاثاء",
  "الأربعاء",
  "الخميس",
  "الجمعة",
  "السبت",
];

function StoreHours({ hours }: { hours: PublishedStore["weeklyHours"] }) {
  const [expanded, setExpanded] = useState(false);
  return (
    <Stack gap="xs">
      <Button
        variant="ghost"
        expanded={expanded}
        onPress={() => setExpanded((value) => !value)}
      >
        ساعات العمل الأسبوعية
      </Button>
      {expanded ? (
        <Stack gap="sm" padding="sm">
          <Body color="muted">بتوقيت عدن · تُعرض كل فترة ضمن يوم بدايتها.</Body>
          {hours.every((day) => day.length === 0) ? (
            <Body>لم تُحدَّد فترات عمل.</Body>
          ) : null}
          {hours.map((day, index) =>
            day.length > 0 ? (
              <Stack
                key={weekdays[index]}
                gap="xs"
                padding="xs"
                borderTopWidth={1}
                borderColor="border"
              >
                <Body emphasis="strong">{weekdays[index]}</Body>
                {[...day]
                  .sort((a, b) => a.opensAt.localeCompare(b.opensAt, "en"))
                  .map(({ opensAt, closesAt }) => {
                    const endsTomorrow =
                      closesAt === "24:00" || closesAt < opensAt;
                    const closingTime =
                      closesAt === "24:00" ? "00:00" : closesAt;
                    const period =
                      opensAt === "00:00" && closesAt === "24:00"
                        ? "طوال اليوم"
                        : `من ${opensAt} إلى ${closingTime}${endsTomorrow ? " من اليوم التالي" : ""}`;
                    return <Body key={`${opensAt}-${closesAt}`}>{period}</Body>;
                  })}
              </Stack>
            ) : null,
          )}
        </Stack>
      ) : null}
    </Stack>
  );
}

export function StoreOverview({
  store,
  media,
  mediaImageUri,
  onRetry,
  mediaFailed,
  onMediaRetry,
  handoverMethod,
  onHandoverMethodChange,
  handoverDisabled,
  mapNavigation = false,
  shopping = false,
  distanceText,
  children,
}: {
  store: PublishedStore;
  media?: PublicStoreMedia;
  mediaImageUri?: (id: number, kind: StoreMediaKind, digest: string) => string;
  onRetry?: () => void;
  mediaFailed?: boolean;
  onMediaRetry?: () => void;
  handoverMethod?: HandoverMethod;
  onHandoverMethodChange?: (method: HandoverMethod) => void;
  handoverDisabled?: boolean;
  mapNavigation?: boolean;
  shopping?: boolean;
  distanceText?: string;
  children?: ReactNode;
}) {
  const theme = useDesignTheme();
  const { width } = useWindowDimensions();
  const [failedCover, setFailedCover] = useState<string>();
  const [expandedCover, setExpandedCover] = useState<string>();
  const cover =
    media?.cover && mediaImageUri
      ? mediaImageUri(store.id, "cover", media.cover.digest)
      : undefined;
  return (
    <Stack radius="panel" gap={shopping ? "xs" : "sm"}>
      {!shopping && cover && failedCover !== cover ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel="تكبير صورة غلاف المتجر"
          onPress={() => setExpandedCover(cover)}
        >
          <Image
            source={{ uri: cover }}
            accessibilityLabel={media?.cover?.alt || store.name}
            contentFit="cover"
            cachePolicy="none"
            onError={() => setFailedCover(cover)}
            style={{
              width: "100%",
              aspectRatio: width < 600 ? 1.9 : 2.8,
              maxHeight: 320,
              borderRadius: 16,
            }}
          />
        </Pressable>
      ) : null}
      {!shopping && cover ? (
        <Modal
          visible={expandedCover === cover}
          transparent
          animationType="fade"
          onRequestClose={() => setExpandedCover(undefined)}
        >
          <View
            accessibilityViewIsModal
            style={{
              flex: 1,
              backgroundColor: theme.overlay,
              justifyContent: "center",
              padding: 20,
              gap: 16,
            }}
          >
            <Image
              source={{ uri: cover }}
              accessibilityLabel={media?.cover?.alt || store.name}
              contentFit="contain"
              cachePolicy="none"
              style={{ width: "100%", height: "65%" }}
            />
            <Button onPress={() => setExpandedCover(undefined)}>
              إغلاق الصورة
            </Button>
          </View>
        </Modal>
      ) : null}
      {mediaFailed ? (
        <View style={{ alignSelf: "flex-start" }}>
          <Button
            compact
            variant="tonal"
            onPress={() => {
              setFailedCover(undefined);
              onMediaRetry?.();
            }}
          >
            تحديث صور المتجر
          </Button>
        </View>
      ) : null}
      <Stack
        gap={shopping ? "xs" : "sm"}
        {...(shopping ? { padding: "sm" as const } : {})}
      >
        {shopping ? (
          <Row
            alignItems="center"
            justifyContent="space-between"
            flexWrap="wrap"
            gap="xs"
          >
            <Badge
              tone={
                store.acceptingOrders &&
                (!store.scheduleEnabled || store.openNow)
                  ? "success"
                  : "neutral"
              }
            >
              {store.acceptingOrders &&
              (!store.scheduleEnabled || store.openNow)
                ? "مفتوح للطلبات"
                : "مغلق حاليًا"}
            </Badge>
            {children}
          </Row>
        ) : children ? (
          <Stack background="surface" radius="card" padding="sm" gap="xs">
            {children}
          </Stack>
        ) : null}
        {onRetry ? (
          <Stack background="surface" radius="card" padding="xs">
            <Button variant="ghost" onPress={onRetry}>
              إعادة تحميل المظهر
            </Button>
          </Stack>
        ) : null}
        <Stack
          background="surface"
          radius="card"
          padding={shopping ? "xs" : "sm"}
          gap="xs"
        >
          <StoreFulfillment
            store={store}
            method={handoverMethod}
            onMethodChange={onHandoverMethodChange}
            disabled={handoverDisabled}
            compact
            mapAction={
              !localSimulation ? (
                <StoreMapAction
                  store={store}
                  preview={!mapNavigation}
                  compact
                />
              ) : undefined
            }
          />
          {distanceText ? (
            <Body emphasis="strong" color="accent">
              {distanceText}
            </Body>
          ) : null}
        </Stack>
      </Stack>
      {store.scheduleEnabled ? (
        <Stack background="surface" radius="card" padding="xs">
          <StoreHours hours={store.weeklyHours} />
        </Stack>
      ) : null}
    </Stack>
  );
}
