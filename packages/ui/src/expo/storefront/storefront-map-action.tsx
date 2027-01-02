import type { PublishedStore } from "@bthwani/api-client";
import { useState } from "react";
import { Linking } from "react-native";
import { Body, Button, Row, Stack } from "../components/primitives";
import { localSimulation } from "../development/local-simulation";
import { storeMapUrl } from "./store-map";

function MapConfirmation({
  url,
  hasPoint,
  preview,
  compact,
}: {
  url: string;
  hasPoint: boolean;
  preview: boolean;
  compact: boolean;
}) {
  const [confirming, setConfirming] = useState(false);
  const [failed, setFailed] = useState(false);
  function open() {
    if (!confirming || preview || localSimulation) return;
    setConfirming(false);
    setFailed(false);
    void Linking.openURL(url).catch(() => setFailed(true));
  }
  if (localSimulation)
    return (
      <Body color="muted">
        معاينة الموقع متاحة ضمن بيانات المتجر التجريبية.
      </Body>
    );
  return (
    <Stack gap="xs">
      {confirming ? (
        <>
          <Body color="muted">
            {preview
              ? "فتح الخرائط الخارجية غير مفعّل في المعاينة."
              : hasPoint
                ? "ستُرسل إحداثيات المتجر المنشورة إلى خرائط Google."
                : "سيُرسل عنوان المتجر ومدينته إلى خرائط Google للبحث عنه."}
          </Body>
          <Row gap="sm" flexWrap="wrap">
            {!preview ? (
              <Button compact onPress={open}>
                المتابعة إلى خرائط Google
              </Button>
            ) : null}
            <Button
              compact
              variant="ghost"
              onPress={() => setConfirming(false)}
            >
              إلغاء
            </Button>
          </Row>
        </>
      ) : (
        <Button
          compact
          variant={compact ? "primary" : "secondary"}
          aria-label={
            hasPoint ? "فتح الخريطة" : "البحث عن عنوان المتجر في الخريطة"
          }
          onPress={() => {
            setFailed(false);
            setConfirming(true);
          }}
        >
          {compact
            ? "فتح الخريطة"
            : hasPoint
              ? "فتح الخريطة"
              : "البحث عن عنوان المتجر في الخريطة"}
        </Button>
      )}
      {failed ? (
        <Body role="status" color="warning">
          تعذّر فتح الخرائط. يمكنك استخدام عنوان المتجر الظاهر أعلاه.
        </Body>
      ) : null}
    </Stack>
  );
}

export function StoreMapAction({
  store,
  preview = false,
  compact = false,
}: {
  store: PublishedStore;
  preview?: boolean;
  compact?: boolean;
}) {
  const url = storeMapUrl(store);
  if (localSimulation)
    return (
      <Body color="muted">
        {[store.address, store.city].filter(Boolean).join("، ") ||
          "عنوان المتجر غير متاح"}
      </Body>
    );
  return (
    <MapConfirmation
      key={url}
      url={url}
      hasPoint={!!store.discoveryLocation}
      preview={preview}
      compact={compact}
    />
  );
}
