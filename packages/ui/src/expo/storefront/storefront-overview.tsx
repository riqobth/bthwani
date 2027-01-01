import type {
  HandoverMethod,
  PublicStoreMedia,
  PublishedStore,
  StoreMediaKind,
} from "@bthwani/api-client";
import Feather from "@expo/vector-icons/Feather";
import { Image } from "expo-image";
import { type ReactNode, useState } from "react";
import { Modal, Pressable, Text, useWindowDimensions, View } from "react-native";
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
  preparationControl,
  storeActions,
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
  preparationControl?: ReactNode;
  storeActions?: ReactNode;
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
  const isOpen =
    store.acceptingOrders && (!store.scheduleEnabled || store.openNow);
  if (shopping) {
    const locationLine =
      [store.city, store.address].filter(Boolean).join(" - ") || store.city;
    return (
      <View style={{ gap: 10 }}>
        <View style={{ paddingHorizontal: 14, gap: 10, paddingBottom: 6 }}>
          <View
            style={{
              flexDirection: "row",
              alignItems: "center",
              justifyContent: "space-between",
              backgroundColor: theme.onBrandSurface,
              borderRadius: 24,
              paddingHorizontal: 14,
              paddingVertical: 10,
              gap: 10,
            }}
          >
            <View
              style={{
                flexDirection: "row",
                alignItems: "center",
                gap: 8,
                flexShrink: 0,
              }}
            >
              {children}
            </View>
            <View
              style={{
                width: 2,
                height: 28,
                backgroundColor: theme.storeAccent,
                borderRadius: 2,
              }}
            />
            <View style={{ flex: 1, alignItems: "center", gap: 6 }}>
              {storeActions ? (
                <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                  {storeActions}
                </View>
              ) : (
                <Text
                  numberOfLines={2}
                  style={{
                    color: theme.onBrand,
                    fontSize: 13,
                    fontWeight: "600",
                    textAlign: "center",
                  }}
                >
                  {store.activity || "الطلب مباشرة من المتجر"}
                </Text>
              )}
            </View>
          </View>
          <StoreFulfillment
            store={store}
            method={handoverMethod}
            onMethodChange={onHandoverMethodChange}
            disabled={handoverDisabled}
            hero
          />
          <View
            style={{
              flexDirection: "row",
              alignItems: "center",
              justifyContent: "space-between",
              backgroundColor: theme.onBrandSurface,
              borderRadius: 999,
              paddingHorizontal: 12,
              paddingVertical: 7,
              gap: 8,
            }}
          >
            <View
              style={{
                flexDirection: "row",
                alignItems: "center",
                gap: 6,
                flex: 1,
                minWidth: 0,
              }}
            >
              <Feather
                name="map-pin"
                size={18}
                color={theme.onBrand}
                accessible={false}
              />
              <Text
                numberOfLines={1}
                style={{
                  color: theme.onBrand,
                  fontSize: 14,
                  fontWeight: "600",
                  flexShrink: 1,
                }}
              >
                {locationLine}
              </Text>
            </View>
            {distanceText ? (
              <View
                style={{
                  backgroundColor: theme.storeAccent,
                  borderRadius: 999,
                  paddingHorizontal: 14,
                  paddingVertical: 5,
                }}
              >
                <Text
                  style={{
                    color: theme.onBrand,
                    fontSize: 13,
                    fontWeight: "700",
                  }}
                >
                  {distanceText}
                </Text>
              </View>
            ) : !localSimulation ? (
              <StoreMapAction
                store={store}
                preview={!mapNavigation}
                compact
              />
            ) : null}
          </View>
          {onRetry ? (
            <Button variant="ghost" onPress={onRetry}>
              إعادة تحميل المظهر
            </Button>
          ) : null}
        </View>
        <View
          style={{
            backgroundColor: theme.canvas,
            borderTopLeftRadius: 40,
            minHeight: 54,
            justifyContent: "center",
            paddingLeft: 92,
            paddingRight: 16,
            paddingTop: 12,
            paddingBottom: 12,
            position: "relative",
            overflow: "hidden",
          }}
        >
          <View
            accessibilityLabel={isOpen ? "مفتوح للطلبات" : "مغلق حاليًا"}
            style={{
              position: "absolute",
              top: 0,
              left: 0,
              backgroundColor: isOpen ? theme.storeAccent : theme.muted,
              paddingTop: 14,
              paddingBottom: 14,
              paddingLeft: 18,
              paddingRight: 20,
              borderBottomRightRadius: 44,
              minWidth: 82,
              alignItems: "center",
              justifyContent: "center",
            }}
          >
            <Text
              style={{ color: theme.onBrand, fontSize: 13, fontWeight: "700" }}
            >
              {isOpen ? "مفتوح" : "مغلق"}
            </Text>
          </View>
          <View style={{ alignItems: "center" }}>
            {preparationControl}
          </View>
        </View>
      </View>
    );
  }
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
