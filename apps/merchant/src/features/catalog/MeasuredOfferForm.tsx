import {
  measurementUnit,
  type MeasurementKind,
  type MeasureUnit,
  type OwnerVariableOffer,
  type SharedCatalogueVariant,
} from "@bthwani/api-client";
import { Body, Button, Field, Row, Stack } from "@bthwani/ui-expo/components";

const kindLabel: Record<MeasurementKind, string> = {
  mass: "وزن",
  volume: "حجم",
  length: "طول",
};
const standardUnit: Record<MeasurementKind, string> = {
  mass: "كغ",
  volume: "لتر",
  length: "متر",
};

type Props = {
  creating: boolean;
  editing?: OwnerVariableOffer;
  query: string;
  setQuery: (value: string) => void;
  matches?: SharedCatalogueVariant[];
  variant?: SharedCatalogueVariant;
  setVariant: (row: SharedCatalogueVariant) => void;
  kind: MeasurementKind;
  setKind: (kind: MeasurementKind) => void;
  unit: MeasureUnit;
  availableBase: number | null;
  changeUnit: (next: MeasureUnit) => void;
  stock: string;
  setStock: (value: string) => void;
  rate: string;
  setRate: (value: string) => void;
  currency: string;
  setCurrency: (value: string) => void;
  available: boolean;
  toggleAvailable: () => void;
  disabled: boolean;
  valid: boolean;
  onSearch: () => void;
  onSubmit: () => void;
  onClose: () => void;
};

export function MeasuredOfferForm({
  creating,
  editing,
  query,
  setQuery,
  matches,
  variant,
  setVariant,
  kind,
  setKind,
  unit,
  availableBase,
  changeUnit,
  stock,
  setStock,
  rate,
  setRate,
  currency,
  setCurrency,
  available,
  toggleAvailable,
  disabled,
  valid,
  onSearch,
  onSubmit,
  onClose,
}: Props) {
  return (
    <Stack gap="sm">
      {creating ? (
        <>
          <Field
            label="اسم المنتج أو الباركود"
            value={query}
            onChangeText={setQuery}
            disabled={disabled}
          />
          <Button variant="secondary" disabled={disabled} onPress={onSearch}>
            بحث عن منتج مشترك
          </Button>
          {matches?.map((row) => (
            <Button
              key={row.variantId}
              variant={variant?.variantId === row.variantId ? "tonal" : "ghost"}
              selected={variant?.variantId === row.variantId}
              disabled={disabled}
              onPress={() => setVariant(row)}
            >
              {row.title} · {row.label}
            </Button>
          ))}
          <Row gap="sm" flexWrap="wrap">
            {(["mass", "volume", "length"] as const).map((value) => (
              <Button
                key={value}
                selected={kind === value}
                variant={kind === value ? "primary" : "secondary"}
                disabled={disabled}
                onPress={() => setKind(value)}
              >
                {kindLabel[value]}
              </Button>
            ))}
          </Row>
          <Row gap="sm">
            <Button
              selected={unit === "base"}
              disabled={disabled || availableBase === null}
              onPress={() => changeUnit("base")}
            >
              {measurementUnit(kind)}
            </Button>
            <Button
              selected={unit === "standard"}
              disabled={disabled || availableBase === null}
              onPress={() => changeUnit("standard")}
            >
              {standardUnit[kind]}
            </Button>
          </Row>
          <Field
            label={`الرصيد الأولي (${unit === "base" ? measurementUnit(kind) : standardUnit[kind]})`}
            value={stock}
            onChangeText={setStock}
            keyboardType={unit === "base" ? "numeric" : "decimal-pad"}
            disabled={disabled}
          />
        </>
      ) : (
        <Body>
          {editing?.title} · {kindLabel[kind]}
        </Body>
      )}
      <Field
        label={`السعر لكل 1 ${standardUnit[kind]} بالوحدة النقدية الصغرى`}
        value={rate}
        onChangeText={setRate}
        keyboardType="numeric"
        disabled={disabled}
      />
      <Field
        label="العملة"
        value={currency}
        onChangeText={setCurrency}
        disabled={disabled}
      />
      <Button
        variant="secondary"
        selected={available}
        disabled={disabled}
        onPress={toggleAvailable}
      >
        {available ? "متاح للبيع" : "متوقف"}
      </Button>
      <Button
        variant="primary"
        disabled={disabled || !valid}
        onPress={onSubmit}
      >
        حفظ عرض القياس
      </Button>
      <Button variant="ghost" disabled={disabled} onPress={onClose}>
        إغلاق التحرير
      </Button>
    </Stack>
  );
}
