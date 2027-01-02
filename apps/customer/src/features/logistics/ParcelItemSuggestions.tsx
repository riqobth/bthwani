import { Body, Button, Row, Stack } from "@bthwani/ui/components";
import { useDesignTheme } from "@bthwani/ui/theme";
import Feather from "@expo/vector-icons/Feather";
import { useState } from "react";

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
}: {
  description: string;
  onChange: (value: string) => void;
  disabled: boolean;
}) {
  const theme = useDesignTheme();
  const [other, setOther] = useState(false);
  const [lengthWarning, setLengthWarning] = useState(false);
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
  }

  return (
    <Stack gap="xs" testID="parcel-item-suggestions">
      <Body emphasis="strong">ماذا تريد توصيله؟</Body>
      <Row gap="xs" flexWrap="wrap">
        {suggestions.map(({ label, icon }) => (
          <Button
            key={label}
            compact
            touchTarget
            selected={active === label}
            variant={active === label ? "tonal" : "secondary"}
            disabled={disabled}
            aria-label={label}
            onPress={() => select(label)}
          >
            <Feather name={icon} size={16} color={theme.accent} /> {label}
          </Button>
        ))}
      </Row>
      {lengthWarning ? (
        <Body role="status" color="warning">
          اختصر وصف الغرض لإضافة النوع.
        </Body>
      ) : null}
    </Stack>
  );
}
