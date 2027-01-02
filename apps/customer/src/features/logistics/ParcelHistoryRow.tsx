import { useState } from 'react';
import {
  formatMoney,
  formatParcelWeight,
  parcelQuoteExpired,
  parcelQuoteTimeLabel,
  parseHandoffProofInput,
  type ParcelItemType,
  type ParcelRequest,
  type ParcelSizeClass,
  type ParcelStatus,
} from '@bthwani/api-client';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
import {
  Badge,
  Body,
  Button,
  Field,
  ItemTitle,
  Row,
  Stack,
} from '@bthwani/ui/components';

const statusMeta: Record<ParcelStatus, { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }> = {
  requested: { label: 'طلب جديد', tone: 'warning' },
  quoted: { label: 'تم التسعير', tone: 'accent' },
  accepted: { label: 'مقبول', tone: 'accent' },
  in_transit: { label: 'في الطريق', tone: 'accent' },
  exception: { label: 'تعذّر التسليم', tone: 'warning' },
  delivered: { label: 'تم التسليم', tone: 'success' },
  returned: { label: 'مرتجع', tone: 'neutral' },
  cancelled: { label: 'ملغي', tone: 'neutral' },
};

const exceptionReasonLabels: Record<string, string> = {
  recipient_unavailable: 'المستلم غير متاح',
  invalid_address: 'عنوان غير صحيح',
  recipient_refused: 'رفض الاستلام',
  damaged: 'غرض تالف',
  other: 'سبب آخر',
};

const itemTypeLabels: Record<ParcelItemType, string> = {
  documents: 'مستندات',
  food: 'أطعمة',
  electronics: 'إلكترونيات',
  clothing: 'ملابس',
  other: 'أخرى',
};

const sizeClassLabels: Record<ParcelSizeClass, string> = {
  small: 'صغير',
  medium: 'متوسط',
  large: 'كبير',
  oversized: 'كبير جدًا',
};

function ParcelDeliveryConfirmation({
  busy,
  onConfirm,
}: {
  busy: boolean;
  onConfirm: (code: string) => Promise<void>;
}) {
  const [code, setCode] = useState('');
  const proof = parseHandoffProofInput(code);
  return (
    <Stack gap="xs">
      <Body>بعد استلام الغرض، أدخل الرمز الذي يعرضه الكابتن لتأكيد التسليم.</Body>
      <Field
        aria-label="رمز تسليم الغرض"
        value={code}
        onChangeText={setCode}
        maxLength={8}
        autoCapitalize="none"
        autoCorrect={false}
        disabled={busy}
      />
      <Button
        disabled={busy || !proof}
        onPress={() => {
          if (proof) {
            void onConfirm(proof);
            setCode('');
          }
        }}
      >
        تأكيد استلام الغرض
      </Button>
    </Stack>
  );
}

type Props = {
  row: ParcelRequest;
  busy: boolean;
  quoteNow: number;
  quoteReview: { id: number; revision: number } | null;
  onReviewQuote: (review: { id: number; revision: number } | null) => void;
  onApproveQuote: (row: ParcelRequest) => Promise<void>;
  onConfirmDelivery: (row: ParcelRequest, code: string) => Promise<void>;
  onCancel: (row: ParcelRequest) => Promise<void>;
};

export function ParcelHistoryRow({
  row,
  busy,
  quoteNow,
  quoteReview,
  onReviewQuote,
  onApproveQuote,
  onConfirmDelivery,
  onCancel,
}: Props) {
  return (
    <Stack testID={`parcel-history-row-${row.id}`} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
      <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
        <ItemTitle>{`طلب وصل لي #${row.id}`}</ItemTitle>
        <Badge tone={statusMeta[row.status].tone}>{statusMeta[row.status].label}</Badge>
      </Row>
      <AssignedVehicleLabel vehicle={row.assignedVehicle} />
      <Body>{row.parcelDescription}</Body>
      {row.itemType || row.sizeClass || row.weightGrams || row.fragile ? (
        <Row gap="xs" flexWrap="wrap">
          {row.itemType ? <Badge tone="neutral">{itemTypeLabels[row.itemType]}</Badge> : null}
          {row.sizeClass ? <Badge tone="neutral">{sizeClassLabels[row.sizeClass]}</Badge> : null}
          {row.weightGrams ? <Badge tone="neutral">{formatParcelWeight(row.weightGrams)}</Badge> : null}
          {row.fragile ? <Badge tone="warning">قابل للكسر</Badge> : null}
        </Row>
      ) : null}
      <Body size="caption" color="muted">{`من: ${row.pickupAddress} · إلى: ${row.dropoffAddress} (${row.recipientName})`}</Body>
      {row.pickupAccessNote ? <Body size="caption" color="muted">{`تفاصيل الاستلام: ${row.pickupAccessNote}`}</Body> : null}
      {row.pickupLatitude != null && row.pickupLongitude != null ? (
        <Body size="caption" color="muted">{`إحداثيات الاستلام: ${row.pickupLatitude.toFixed(5)}, ${row.pickupLongitude.toFixed(5)}`}</Body>
      ) : null}
      {row.dropoffAccessNote ? <Body size="caption" color="muted">{`تفاصيل التسليم: ${row.dropoffAccessNote}`}</Body> : null}
      {row.dropoffLatitude != null && row.dropoffLongitude != null ? (
        <Body size="caption" color="muted">{`إحداثيات التسليم: ${row.dropoffLatitude.toFixed(5)}, ${row.dropoffLongitude.toFixed(5)}`}</Body>
      ) : null}
      {row.quoteMinor !== null && row.quoteMinor !== undefined && row.quoteCurrency ? (
        <Body emphasis="strong" color="accent">{`عرض السعر: ${formatMoney(row.quoteMinor, row.quoteCurrency)}`}</Body>
      ) : null}
      {row.status === 'quoted' && row.quoteExpiresAt ? (
        <Body color="muted">ينتهي العرض {parcelQuoteTimeLabel(row.quoteExpiresAt)}</Body>
      ) : null}
      {row.operatorNote ? <Body size="caption" color="muted">{`ملاحظة: ${row.operatorNote}`}</Body> : null}
      {row.paymentStatus === 'refunded' ? <Body role="status">أُعيد المبلغ إلى رصيدك.</Body> : null}
      {row.paymentStatus === 'settled' ? <Body size="caption" color="muted">تم تسوية الدفع بعد التسليم.</Body> : null}
      {row.exceptionReason ? (
        <Body size="caption" color="warning">
          {`تعذّر التسليم (${row.exceptionCount ?? 1}): ${exceptionReasonLabels[row.exceptionReason] ?? row.exceptionReason}${row.exceptionNote ? ` — ${row.exceptionNote}` : ''}`}
        </Body>
      ) : null}
      {row.status === 'quoted' && parcelQuoteExpired(row.quoteExpiresAt, quoteNow) ? (
        <Body role="status">انتهى عرض السعر. انتظر تحديثه من المشغل.</Body>
      ) : row.status === 'quoted' && row.quoteApproved ? (
        <Body role="status">تم دفع السعر من الرصيد، بانتظار الكابتن.</Body>
      ) : null}
      {row.status === 'quoted' &&
      !parcelQuoteExpired(row.quoteExpiresAt, quoteNow) &&
      !row.quoteApproved &&
      row.quoteMinor != null &&
      row.quoteCurrency ? (
        quoteReview?.id === row.id && quoteReview.revision === row.revision ? (
          <Stack gap="xs">
            <Body>{`سيُخصم ${formatMoney(row.quoteMinor, row.quoteCurrency)} من رصيدك. يُعاد الرصيد عند الإلغاء قبل الاستلام أو إرجاع الغرض.`}</Body>
            <Button disabled={busy} onPress={() => void onApproveQuote(row)}>تأكيد الدفع من الرصيد</Button>
            <Button variant="ghost" disabled={busy} onPress={() => onReviewQuote(null)}>رجوع</Button>
          </Stack>
        ) : (
          <Button disabled={busy} onPress={() => onReviewQuote({ id: row.id, revision: row.revision })}>
            مراجعة عرض السعر
          </Button>
        )
      ) : null}
      {row.status === 'in_transit' ? (
        <ParcelDeliveryConfirmation busy={busy} onConfirm={code => onConfirmDelivery(row, code)} />
      ) : null}
      {row.status === 'requested' || row.status === 'quoted' ? (
        <Button compact variant="ghost" disabled={busy} onPress={() => void onCancel(row)}>إلغاء الطلب</Button>
      ) : null}
    </Stack>
  );
}
