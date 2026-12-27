import { createContext, useContext, useState, type ReactNode } from "react";
import { Pressable, useWindowDimensions } from "react-native";
import Feather from "@expo/vector-icons/Feather";
import { Body, Row, Stack } from "@bthwani/ui-expo/components";
import { useDesignTheme } from "@bthwani/ui-expo/theme";

type Dock = { total: string; open: () => void };
type DockContext = { dock: Dock | null; setDock: (value: Dock | null) => void };
const Context = createContext<DockContext | null>(null);

export function CustomerCartDockProvider({
  children,
}: {
  children: ReactNode;
}) {
  const [dock, setDock] = useState<Dock | null>(null);
  return (
    <Context.Provider value={{ dock, setDock }}>{children}</Context.Provider>
  );
}

export function useCustomerCartDock() {
  return useContext(Context)?.setDock;
}

export function CustomerCartDock() {
  const dock = useContext(Context)?.dock;
  const { width } = useWindowDimensions();
  const theme = useDesignTheme();
  if (!dock || width >= 1100) return null;
  return (
    <Stack
      background="surface"
      padding="sm"
      borderTopWidth={1}
      borderColor="border"
    >
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={`عرض الفاتورة · ${dock.total}`}
        onPress={dock.open}
      >
        <Row
          background="tint"
          radius="control"
          padding="md"
          alignItems="center"
          justifyContent="space-between"
        >
          <Body color="accent" emphasis="strong">
            عرض الفاتورة
          </Body>
          <Row alignItems="center" gap="xs">
            <Body color="accent" emphasis="strong">
              {dock.total}
            </Body>
            <Feather name="chevron-left" size={20} color={theme.accent} />
          </Row>
        </Row>
      </Pressable>
    </Stack>
  );
}
