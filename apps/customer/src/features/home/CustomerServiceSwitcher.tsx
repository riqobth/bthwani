import Feather from "@expo/vector-icons/Feather";
import MaterialCommunityIcons from "@expo/vector-icons/MaterialCommunityIcons";
import { controlMetrics, elevation, radii, spacing } from "@bthwani/design-system";
import { Body } from "@bthwani/ui/components";
import { useDesignTheme } from "@bthwani/ui/theme";
import { useRef, useState, type ComponentProps, type ComponentRef } from "react";
import { Modal, Platform, Pressable, StyleSheet, View, useWindowDimensions } from "react-native";
import { customerServicePopoverPosition } from "./customer-service-popover";
import type { CustomerServiceKey } from "./customer-service-selection";

const services = [
  ["shopping", "التسوق والتوصيل", "shopping-bag"],
  ["rides", "نقل الركاب", "navigation"],
] as const satisfies readonly (readonly [CustomerServiceKey, string, ComponentProps<typeof Feather>["name"]])[];

export function CustomerServiceSwitcher({
  current,
  onSelect,
}: {
  current: CustomerServiceKey;
  onSelect: (service: CustomerServiceKey) => void;
}) {
  const theme = useDesignTheme();
  const { width, height } = useWindowDimensions();
  const trigger = useRef<ComponentRef<typeof Pressable>>(null);
  const selectedOption = useRef<ComponentRef<typeof Pressable>>(null);
  const [anchor, setAnchor] = useState<{ x: number; y: number; width: number; height: number } | null>(null);
  const position = anchor ? customerServicePopoverPosition(anchor, width, height) : null;

  function open() {
    trigger.current?.measureInWindow((x, y, width, height) => setAnchor({ x, y, width, height }));
  }

  function close() {
    setAnchor(null);
    if (Platform.OS === "web") requestAnimationFrame(() => trigger.current?.focus());
  }

  return <>
    <Pressable
      ref={trigger}
      accessibilityRole="button"
      accessibilityLabel="تغيير الخدمة"
      accessibilityState={{ expanded: !!anchor }}
      aria-expanded={!!anchor}
      aria-haspopup="dialog"
      hitSlop={4}
      onPress={open}
      style={({ pressed }) => ({
        width: 36, height: 36, borderRadius: 18,
        backgroundColor: pressed || anchor ? theme.tint : theme.control,
        alignItems: "center", justifyContent: "center",
      })}
    >
      <Feather name="grid" size={18} color={theme.text} />
    </Pressable>
    <Modal
      visible={!!anchor}
      transparent
      animationType="none"
      onRequestClose={close}
      onShow={() => {
        if (Platform.OS === "web") selectedOption.current?.focus();
      }}
    >
      <View style={{ flex: 1 }}>
        <Pressable
          accessible={false}
          importantForAccessibility="no"
          onPress={close}
          style={StyleSheet.absoluteFill}
        />
        {position ? <View
          accessibilityViewIsModal
          accessibilityLabel="الخدمات"
          style={[elevation.card, {
            position: "absolute", top: position.top, alignSelf: "center",
            transform: [{ translateX: position.left + Math.min(220, width - 24) / 2 - width / 2 }],
            width: Math.min(220, width - 24), flexDirection: "row", justifyContent: "space-around",
            backgroundColor: theme.surface, borderColor: theme.border, borderWidth: 1,
            borderRadius: radii.panel, padding: spacing.sm,
          }]}
        >
          {services.map(([id, label, icon]) => <Pressable
            key={id}
            ref={id === current ? selectedOption : undefined}
            accessibilityRole="button"
            accessibilityLabel={label}
            accessibilityState={{ selected: id === current }}
            aria-pressed={id === current}
            onPress={() => { close(); onSelect(id); }}
            style={({ pressed }) => ({
              flex: 1, minWidth: 0, minHeight: controlMetrics.compactHeight,
              alignItems: "center", justifyContent: "center", gap: spacing.xxs,
              opacity: pressed ? 0.75 : 1, borderRadius: radii.control,
            })}
          >
            <View style={{
              width: 44, height: 44, borderRadius: 22, borderWidth: 1,
              borderColor: id === current ? theme.accent : theme.controlBorder,
              backgroundColor: id === current ? theme.tint : theme.control,
              alignItems: "center", justifyContent: "center",
            }}>
              {id === "rides" ? <MaterialCommunityIcons name="taxi" size={22} color={theme.accent} /> :
                <Feather name={icon} size={21} color={theme.accent} />}
            </View>
            <Body size="caption" align="center" color={id === current ? "accent" : "text"}>{label}</Body>
          </Pressable>)}
        </View> : null}
      </View>
    </Modal>
  </>;
}
