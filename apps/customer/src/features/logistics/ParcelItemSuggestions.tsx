import { Body, Stack } from "@bthwani/ui/components";
import { useDesignTheme } from "@bthwani/ui/theme";
import { controlMetrics, radii, spacing } from "@bthwani/design-system";
import Feather from "@expo/vector-icons/Feather";
import { useState } from "react";
import { Pressable, useWindowDimensions, View } from "react-native";

const suggestions = [
  { label: "مستندات", icon: "file-text" },
  { label: "أطعمة", icon: "coffee" },
  { label: "إلكترونيات", icon: "smartphone" },
  { label: "ملابس", icon: "shopping-bag" },
  { label: "أخرى", icon: "more-horizontal" },
] as const;

// These are editable description suggestions, not the Operator's classification.
export function ParcelItemSuggestions({
  description,
  onChange,
  disabled,
  expanded = false,
  onSelected,
}: {
  description: string;
  onChange: (value: string) => void;
  disabled: boolean;
  expanded?: boolean;
  onSelected?: () => void;
}) {
  const theme = useDesignTheme();
  const { width, fontScale } = useWindowDimensions();
  const columns = width / fontScale >= 360 ? 3 : 2;
  const rows = !expanded ? [suggestions] : columns === 3
    ? [suggestions.slice(0, 3), suggestions.slice(3)]
    : [suggestions.slice(0, 2), suggestions.slice(2, 4), suggestions.slice(4)];
  const [other, setOther] = useState(false);
  const [lengthWarning, setLengthWarning] = useState(false);
  const [focused, setFocused] = useState<string>();
  const selected = suggestions.find(
    ({ label }) =>
      label !== "أخرى" &&
      (description === label || description.startsWith(`${label} — `)),
  );
  const active = selected?.label ?? (other ? "أخرى" : undefined);

  function select(label: (typeof suggestions)[number]["label"]) {
    const detail = selected
      ? description.slice(selected.label.length).replace(/^ — /, "")
      : description;
    if (label === "أخرى") {
      setLengthWarning(false);
      setOther(true);
      onChange(detail);
      onSelected?.();
      return;
    }
    const next = detail ? `${label} — ${detail}` : label;
    if (next.length > 200) {
      setLengthWarning(true);
      return;
    }
    setLengthWarning(false);
    setOther(false);
    onChange(next);
    onSelected?.();
  }

  return (
    <Stack gap="xs" testID="parcel-item-suggestions">
      <Body emphasis="strong">ماذا تريد توصيله؟</Body>
      {rows.map((row) => (
        <View key={row[0].label} style={{ flexDirection: "row", gap: spacing.sm }}>
          {row.map(({ label, icon }) => {
            const selected = active === label;
            return <Pressable key={label} accessibilityRole="button" accessibilityLabel={label}
              accessibilityState={{ selected, disabled }} aria-pressed={selected}
              disabled={disabled} onPress={() => select(label)}
              onFocus={() => setFocused(label)} onBlur={() => setFocused(undefined)}
              style={({ pressed }) => ({
                flex: 1, minWidth: 0, minHeight: controlMetrics.compactHeight + spacing.md,
                borderRadius: radii.control, borderWidth: selected || focused === label ? 2 : 1,
                borderColor: focused === label ? theme.focus : selected ? theme.accent : theme.border,
                backgroundColor: selected || pressed ? theme.tint : theme.surface,
                alignItems: "center", justifyContent: "center", gap: spacing.xs,
                padding: spacing.xs,
              })}>
              <Feather name={icon} size={18} color={selected ? theme.accent : theme.text} accessible={false} />
              <Body size="caption" color={selected ? "accent" : "text"}>{label}</Body>
            </Pressable>;
          })}
        </View>
      ))}
      {lengthWarning ? (
        <Body role="status" color="warning">
          اختصر وصف الغرض لإضافة النوع.
        </Body>
      ) : null}
    </Stack>
  );
}
