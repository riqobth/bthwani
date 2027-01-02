import type { ComponentProps } from "react";
import type Feather from "@expo/vector-icons/Feather";
import { BottomSheet } from "@expo/ui";
import {
  Modal,
  Platform,
  Pressable,
  ScrollView,
  useWindowDimensions,
  View,
} from "react-native";
import { radii, spacing } from "@bthwani/design-system";
import { AccountMenuRow } from "../components/AccountMenuRow";
import { Body, Button, SectionTitle, Stack } from "../components/primitives";
import { useDesignTheme } from "../theme/provider";

export type NavigationDirectoryGroup<T extends string> = {
  label: string;
  items: readonly (readonly [
    T,
    string,
    ComponentProps<typeof Feather>["name"],
  ])[];
};

export function NavigationDirectory<T extends string>({
  visible,
  groups,
  current,
  disabled = false,
  title = "المزيد",
  currentLabel,
  onClose,
  onSelect,
}: {
  visible: boolean;
  groups: readonly NavigationDirectoryGroup<T>[];
  current: T;
  disabled?: boolean;
  title?: string;
  currentLabel?: string;
  onClose: () => void;
  onSelect: (id: T) => void;
}) {
  const theme = useDesignTheme(),
    { height } = useWindowDimensions();
  const sheetContent = (
    <View
      style={{
        height: Math.max(240, height * (Platform.OS === "android" ? 0.78 : 0.86)),
        gap: spacing.md,
      }}
    >
      <SectionTitle>{title}</SectionTitle>
      {currentLabel ? (
        <Body role="status" color="muted">
          {currentLabel}
        </Body>
      ) : null}
      <ScrollView
        style={{ flex: 1 }}
        showsVerticalScrollIndicator={false}
        keyboardShouldPersistTaps="handled"
        contentContainerStyle={{ gap: spacing.lg, paddingBottom: spacing.sm }}
      >
        {groups.map((group) => (
          <Stack key={group.label} gap="sm">
            <Body emphasis="strong" color="muted">
              {group.label}
            </Body>
            {group.items.map(([id, label, icon]) => (
              <AccountMenuRow
                key={id}
                label={label}
                icon={icon}
                selected={id === current}
                disabled={disabled}
                onPress={() => onSelect(id)}
              />
            ))}
          </Stack>
        ))}
      </ScrollView>
      <Button
        variant="secondary"
        onPress={onClose}
      >{`إغلاق ${title}`}</Button>
    </View>
  );

  // @expo/ui BottomSheet on Android hosts children inside a Compose ModalBottomSheet Dialog
  // without a React RootView ancestor, which breaks touch handling and crashes nested Host views.
  if (Platform.OS === "android") {
    return (
      <Modal
        visible={visible}
        transparent
        animationType="slide"
        statusBarTranslucent={false}
        onRequestClose={onClose}
      >
        <View style={{ flex: 1, justifyContent: "flex-end" }}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={`إغلاق ${title}`}
            onPress={onClose}
            style={{
              position: "absolute",
              top: 0,
              right: 0,
              bottom: 0,
              left: 0,
              backgroundColor: theme.overlay,
            }}
          />
          <View
            style={{
              backgroundColor: theme.canvas,
              borderTopLeftRadius: radii.card,
              borderTopRightRadius: radii.card,
              paddingHorizontal: spacing.lg,
              paddingTop: spacing.sm,
              paddingBottom: 64,
              gap: spacing.sm,
            }}
          >
            <View
              style={{
                alignSelf: "center",
                width: 40,
                height: 4,
                borderRadius: radii.pill,
                backgroundColor: theme.border,
              }}
            />
            {sheetContent}
          </View>
        </View>
      </Modal>
    );
  }

  return (
    <BottomSheet
      isPresented={visible}
      onDismiss={onClose}
      snapPoints={["full"]}
      containerColor={theme.canvas}
      contentColor={theme.text}
      contentPadding={spacing.lg}
    >
      {sheetContent}
    </BottomSheet>
  );
}
