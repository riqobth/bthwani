import { formatParcelWeight, type ParcelItemType, type ParcelPolicy, type ParcelSizeClass } from '@bthwani/api-client';
import { Body, Button, Field, Row, Stack } from '@bthwani/ui/components';

const itemTypeOptions: { value: ParcelItemType; label: string }[] = [
  { value: 'documents', label: 'مستندات' },
  { value: 'food', label: 'أطعمة' },
  { value: 'electronics', label: 'إلكترونيات' },
  { value: 'clothing', label: 'ملابس' },
  { value: 'other', label: 'أخرى' },
];

const sizeClassOptions: { value: ParcelSizeClass; label: string }[] = [
  { value: 'small', label: 'صغير' },
  { value: 'medium', label: 'متوسط' },
  { value: 'large', label: 'كبير' },
  { value: 'oversized', label: 'كبير جدًا' },
];

type Props = {
  parcelPolicy: ParcelPolicy | null | undefined;
  itemType: ParcelItemType | null;
  setItemType: React.Dispatch<React.SetStateAction<ParcelItemType | null>>;
  sizeClass: ParcelSizeClass | null;
  setSizeClass: React.Dispatch<React.SetStateAction<ParcelSizeClass | null>>;
  weightKg: string;
  setWeightKg: (value: string) => void;
  fragile: boolean;
  setFragile: React.Dispatch<React.SetStateAction<boolean>>;
  disabled: boolean;
  loading: boolean;
  busy: boolean;
  onReloadPolicy: () => void;
};

export function ParcelPolicyFields({
  parcelPolicy, itemType, setItemType, sizeClass, setSizeClass,
  weightKg, setWeightKg, fragile, setFragile, disabled, loading, busy, onReloadPolicy,
}: Props) {
  return (
    <>
      {parcelPolicy !== undefined ? (
        <Stack gap="xs">
          <Body size="caption" color="muted">{parcelPolicy ? 'نوع الشحنة · مطلوب' : 'نوع الشحنة · اختياري'}</Body>
          <Row gap="xs" flexWrap="wrap">
            {itemTypeOptions.filter(opt => !parcelPolicy || parcelPolicy.allowedItemTypes.includes(opt.value)).map(opt => (
              <Button key={opt.value} compact selected={itemType === opt.value}
                variant={itemType === opt.value ? 'tonal' : 'secondary'} disabled={disabled}
                onPress={() => setItemType(prev => (prev === opt.value ? null : opt.value))}>
                {opt.label}
              </Button>
            ))}
          </Row>
        </Stack>
      ) : null}
      {parcelPolicy !== undefined ? (
        <Stack gap="xs">
          <Body size="caption" color="muted">{parcelPolicy ? 'الحجم التقريبي · مطلوب' : 'الحجم التقريبي · اختياري'}</Body>
          <Row gap="xs" flexWrap="wrap">
            {sizeClassOptions.filter(opt => !parcelPolicy || parcelPolicy.allowedSizeClasses.includes(opt.value)).map(opt => (
              <Button key={opt.value} compact selected={sizeClass === opt.value}
                variant={sizeClass === opt.value ? 'tonal' : 'secondary'} disabled={disabled}
                onPress={() => setSizeClass(prev => (prev === opt.value ? null : opt.value))}>
                {opt.label}
              </Button>
            ))}
          </Row>
        </Stack>
      ) : null}
      <Row gap="sm" alignItems="flex-end" flexWrap="wrap">
        <Field label={parcelPolicy ? 'الوزن بالكيلوجرام · مطلوب' : 'الوزن بالكيلوجرام · اختياري'} value={weightKg} onChangeText={setWeightKg}
          keyboardType="decimal-pad" maxLength={8} disabled={disabled} />
        {parcelPolicy?.allowFragile !== false ? <Button compact selected={fragile} variant={fragile ? 'tonal' : 'secondary'} disabled={disabled}
          onPress={() => setFragile(prev => !prev)}>
          {fragile ? 'قابل للكسر ✓' : 'قابل للكسر'}
        </Button> : null}
      </Row>
      {parcelPolicy?.allowFragile === false ? <Body size="caption" color="warning">سياسة الخدمة الحالية لا تقبل الشحنات القابلة للكسر.</Body> : null}
      {parcelPolicy ? (
        <Body size="caption" color="muted">
          {`الحد الأقصى للوزن · ${formatParcelWeight(parcelPolicy.maxWeightGrams)}`}
        </Body>
      ) : null}
      {parcelPolicy === undefined && !loading ? (
        <Button variant="secondary" disabled={busy} onPress={onReloadPolicy}>
          إعادة تحميل سياسة وصل لي
        </Button>
      ) : null}
    </>
  );
}
