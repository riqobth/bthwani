import { useState, type ComponentProps } from "react";
import Feather from "@expo/vector-icons/Feather";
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
import { Body, Button, Field, Row, SectionTitle, Stack } from "../components/primitives";
import { useDesignTheme } from "../theme/provider";

export type NavigationDirectoryItem<T extends string> =
  | readonly [T, string, ComponentProps<typeof Feather>["name"]]
  | readonly [T, string, ComponentProps<typeof Feather>["name"], string];

export type NavigationDirectoryGroup<T extends string> = {
  label: string;
  items: readonly NavigationDirectoryItem<T>[];
};

export function NavigationDirectory<T extends string>({
  visible,
  groups,
  current,
  disabled = false,
  title = "المزيد",
  currentLabel,
  footerAction,
  onClose,
  onSelect,
}: {
  visible: boolean;
  groups: readonly NavigationDirectoryGroup<T>[];
  current: T;
  disabled?: boolean;
  title?: string;
  currentLabel?: string;
  footerAction?: {
    label: string;
    description?: string;
    icon: ComponentProps<typeof Feather>["name"];
    onPress: () => void;
  };
  onClose: () => void;
  onSelect: (id: T) => void;
}) {
  const theme = useDesignTheme(),
    { height } = useWindowDimensions();
  const [viewMode, setViewMode] = useState<"grid" | "list">("grid");
  const [query, setQuery] = useState("");
  const normalizedQuery = query.trim().toLowerCase();
  const filteredGroups = groups
    .map((group) => ({
      ...group,
      items: normalizedQuery
        ? group.items.filter(([, label]) =>
            label.toLowerCase().includes(normalizedQuery),
          )
        : group.items,
    }))
    .filter((group) => group.items.length > 0);
  const allItems = filteredGroups.flatMap((group) => group.items);
  const sheetContent = (
    <View
      style={{
        height: Math.max(240, height * (Platform.OS === "android" ? 0.78 : 0.86)),
        gap: spacing.sm,
      }}
    >
      <Row alignItems="center" justifyContent="space-between" gap="sm">
        <SectionTitle>{title}</SectionTitle>
        <Row gap="xs">
          <Button
            compact
            selected={viewMode === "grid"}
            variant={viewMode === "grid" ? "tonal" : "secondary"}
            onPress={() => setViewMode("grid")}
          >
            شبكة
          </Button>
          <Button
            compact
            selected={viewMode === "list"}
            variant={viewMode === "list" ? "tonal" : "secondary"}
            onPress={() => setViewMode("list")}
          >
            قائمة
          </Button>
        </Row>
      </Row>
      <Field
        compact
        aria-label="ابحث في الأقسام"
        placeholder="ابحث في الأقسام…"
        value={query}
        onChangeText={setQuery}
      />
      {currentLabel ? (
        <Body role="status" color="muted">
          {currentLabel}
        </Body>
      ) : null}
      <ScrollView
        style={{ flex: 1 }}
        showsVerticalScrollIndicator={false}
        keyboardShouldPersistTaps="handled"
        contentContainerStyle={{ gap: spacing.md, paddingBottom: spacing.sm }}
      >
        {viewMode === "grid" ? (
          <Stack gap="sm">
            {Array.from(
              { length: Math.ceil(allItems.length / 2) },
              (_, rowIndex) => allItems.slice(rowIndex * 2, rowIndex * 2 + 2),
            ).map((row) => (
              <Row key={row.map(([id]) => id).join("-")} gap="sm">
                {row.map(([id, label, icon, subtitle]) => (
                  <Pressable
                    key={id}
                    accessibilityRole="button"
                    accessibilityLabel={label}
                    accessibilityState={{ selected: id === current, disabled }}
                    disabled={disabled}
                    onPress={() => {
                      setQuery("");
                      onSelect(id);
                    }}
                    style={({ pressed }) => ({
                      flex: 1,
                      minHeight: subtitle ? 98 : 84,
                      padding: spacing.sm,
                      borderRadius: radii.card,
                      borderWidth: 1,
                      borderColor: id === current ? theme.accent : theme.border,
                      backgroundColor:
                        id === current || pressed ? theme.tint : theme.surface,
                      alignItems: "center",
                      justifyContent: "center",
                      gap: spacing.xxs,
                    })}
                  >
                    <View
                      style={{
                        width: 34,
                        height: 34,
                        borderRadius: radii.pill,
                        backgroundColor:
                          id === current ? theme.surface : theme.canvas,
                        alignItems: "center",
                        justifyContent: "center",
                      }}
                    >
                      <Feather
                        name={icon}
                        size={17}
                        color={id === current ? theme.accent : theme.text}
                      />
                    </View>
                    <Body
                      size="caption"
                      align="center"
                      emphasis="strong"
                      color={id === current ? "accent" : "text"}
                    >
                      {label}
                    </Body>
                    {subtitle ? (
                      <Body size="caption" align="center" color="muted">
                        {subtitle}
                      </Body>
                    ) : null}
                  </Pressable>
                ))}
              </Row>
            ))}
          </Stack>
        ) : (
          filteredGroups.map((group) => (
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
                  onPress={() => {
                    setQuery("");
                    onSelect(id);
                  }}
                />
              ))}
            </Stack>
          ))
        )}
        {!allItems.length ? (
          <Body color="muted" align="center">
            لا توجد أقسام مطابقة.
          </Body>
        ) : null}
      </ScrollView>
      {footerAction ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={footerAction.label}
          disabled={disabled}
          onPress={() => {
            setQuery("");
            footerAction.onPress();
          }}
          style={({ pressed }) => ({
            flexDirection: "row",
            alignItems: "center",
            gap: spacing.sm,
            padding: spacing.md,
            borderRadius: radii.card,
            borderWidth: 1,
            borderColor: theme.border,
            backgroundColor: pressed ? theme.tint : theme.surface,
          })}
        >
          <View
            style={{
              width: 34,
              height: 34,
              borderRadius: radii.pill,
              backgroundColor: theme.tint,
              alignItems: "center",
              justifyContent: "center",
            }}
          >
            <Feather name={footerAction.icon} size={17} color={theme.accent} />
          </View>
          <Stack flex={1} gap="xxs">
            <Body size="caption" emphasis="strong">
              {footerAction.label}
            </Body>
            {footerAction.description ? (
              <Body size="caption" color="muted">
                {footerAction.description}
              </Body>
            ) : null}
          </Stack>
          <Feather name="chevron-left" size={16} color={theme.muted} />
        </Pressable>
      ) : null}
      <Button
        variant="secondary"
        onPress={() => {
          setQuery("");
          onClose();
        }}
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
