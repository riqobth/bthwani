import type { StoreAppearance } from "@bthwani/api-client";
import { onColor, radii, spacing } from "@bthwani/design-system";
import Feather from "@expo/vector-icons/Feather";
import { Image } from "expo-image";
import { type ReactNode, useState } from "react";
import {
  Modal,
  Pressable,
  Text,
  useWindowDimensions,
  View,
} from "react-native";
import {
  Body,
  BrandIconAction,
  Button,
  Row,
  Stack,
} from "../components/primitives";
import { useDesignTheme, useDesignTypography } from "../theme/provider";

export function StorefrontIdentity({
  name,
  subtitle,
  appearance,
  logoUri,
  logoAlt,
  shopping = false,
  featuredBackground = false,
  pageTitle = false,
}: {
  name: string;
  subtitle: string;
  appearance?: StoreAppearance;
  logoUri?: string;
  logoAlt?: string;
  shopping?: boolean;
  featuredBackground?: boolean;
  pageTitle?: boolean;
}) {
  const theme = useDesignTheme(),
    typography = useDesignTypography();
  const { width } = useWindowDimensions();
  const [failedLogo, setFailedLogo] = useState<string>();
  const featured = appearance?.template === "featured";
  const foreground =
    featured && (!shopping || featuredBackground)
      ? onColor(appearance.accent)
      : shopping
        ? theme.onBrand
        : theme.onBrand;
  return (
    <Row flex={1} alignItems="center" gap="xs">
      {!shopping && logoUri && failedLogo !== logoUri ? (
        <Image
          source={{ uri: logoUri }}
          accessibilityLabel={logoAlt || name}
          cachePolicy="none"
          onError={() => setFailedLogo(logoUri)}
          style={{
            width: shopping ? 56 : 36,
            height: shopping ? 56 : 36,
            borderRadius: radii.medium,
          }}
        />
      ) : !shopping && appearance && !featured && width >= 600 ? (
        <View
          accessibilityElementsHidden
          importantForAccessibility="no-hide-descendants"
          style={{
            width: shopping ? 56 : 36,
            height: shopping ? 56 : 36,
            borderRadius: radii.medium,
            backgroundColor: appearance?.accent ?? theme.brand,
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          <Feather
            name="shopping-bag"
            size={21}
            color={onColor(appearance?.accent ?? theme.brand)}
          />
        </View>
      ) : null}
      <Stack flex={1} gap="none">
        <Text
          accessibilityRole="header"
          {...(pageTitle ? { role: "heading" as const, "aria-level": 1 } : {})}
          numberOfLines={shopping ? 2 : 1}
          ellipsizeMode="tail"
          style={[
            typography(shopping ? "item" : "section"),
            { color: foreground },
          ]}
        >
          {name}
        </Text>
        {!shopping ? (
          <Text
            numberOfLines={1}
            ellipsizeMode="tail"
            accessibilityLabel={subtitle}
            style={[
              typography("caption"),
              { color: foreground, opacity: 0.88 },
            ]}
          >
            {subtitle}
          </Text>
        ) : null}
      </Stack>
    </Row>
  );
}

export function StorefrontHeader({
  name,
  subtitle,
  appearance,
  logoUri,
  logoAlt,
  cartCount,
  onBack,
  backLabel,
  onSearch,
  onCart,
  onAccount,
  shareAction,
  inquiryAction,
  busy,
  shopping = false,
  coverUri,
  coverAlt,
}: {
  name: string;
  subtitle: string;
  appearance?: StoreAppearance;
  logoUri?: string;
  logoAlt?: string;
  cartCount: number;
  onBack: () => void;
  backLabel: string;
  onSearch: () => void;
  onCart: () => void;
  onAccount: () => void;
  shareAction: ReactNode;
  inquiryAction?: ReactNode;
  busy: boolean;
  shopping?: boolean;
  coverUri?: string;
  coverAlt?: string;
}) {
  const theme = useDesignTheme();
  const { width } = useWindowDimensions();
  const [failedCover, setFailedCover] = useState<string>();
  const [expandedCover, setExpandedCover] = useState(false);
  const back = shopping ? (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={backLabel}
      disabled={busy}
      accessibilityState={{ disabled: busy }}
      onPress={onBack}
      hitSlop={6}
      style={({ pressed }) => ({
        width: 36,
        height: 40,
        alignItems: "center",
        justifyContent: "center",
        opacity: busy ? 0.55 : pressed ? 0.72 : 1,
      })}
    >
      <Feather name="arrow-right" size={24} color={theme.onBrand} />
    </Pressable>
  ) : (
    <BrandIconAction
      label={backLabel}
      disabled={busy}
      onPress={onBack}
      icon={<Feather name="arrow-right" size={22} color={theme.onBrand} />}
    />
  );
  const title = (
    <StorefrontIdentity
      pageTitle
      name={name}
      subtitle={subtitle}
      appearance={appearance}
      logoUri={logoUri}
      logoAlt={logoAlt}
      shopping={shopping}
      featuredBackground={shopping && appearance?.template === "featured"}
    />
  );
  const actions = shopping ? (
    <Row alignItems="center" gap="xs">
      <BrandIconAction
        circular
        surfaceColor={theme.onBrandOverlay}
        label="البحث في المنتجات"
        onPress={onSearch}
        icon={<Feather name="search" size={19} color={theme.onBrand} />}
      />
      <BrandIconAction
        circular
        surfaceColor={theme.onBrandOverlay}
        label="عرض فاتورة المتجر"
        onPress={onCart}
        badge={cartCount}
        icon={<Feather name="shopping-cart" size={19} color={theme.onBrand} />}
      />
      {shareAction}
      <BrandIconAction
        circular
        surfaceColor={theme.onBrandOverlay}
        label="حسابي"
        onPress={onAccount}
        icon={<Feather name="user" size={19} color={theme.onBrand} />}
      />
    </Row>
  ) : (
    <Row alignItems="center" gap="xxs">
      <BrandIconAction
        label="البحث في المنتجات"
        onPress={onSearch}
        icon={<Feather name="search" size={21} color={theme.onBrand} />}
      />
      <BrandIconAction
        label="عرض فاتورة المتجر"
        onPress={onCart}
        badge={cartCount}
        icon={<Feather name="shopping-cart" size={21} color={theme.onBrand} />}
      />
      {shareAction}
      {inquiryAction}
      <BrandIconAction
        label="حسابي"
        onPress={onAccount}
        icon={<Feather name="user" size={21} color={theme.onBrand} />}
      />
    </Row>
  );
  const coverAction = (
    label: string,
    icon: "arrow-right" | "shopping-cart",
    onPress: () => void,
    badge = 0,
  ) => (
    <View>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={badge > 0 ? `${label} (${badge})` : label}
        disabled={busy}
        accessibilityState={{ disabled: busy }}
        onPress={onPress}
        style={{
          width: 44,
          height: 44,
          borderRadius: radii.pill,
          backgroundColor: theme.surface,
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        <View
          aria-hidden
          accessibilityElementsHidden
          importantForAccessibility="no-hide-descendants"
        >
          <Feather name={icon} size={21} color={theme.text} />
        </View>
      </Pressable>
      {badge > 0 ? (
        <View
          pointerEvents="none"
          aria-hidden
          accessibilityElementsHidden
          importantForAccessibility="no-hide-descendants"
          style={{
            position: "absolute",
            top: -3,
            end: -3,
            minWidth: 20,
            height: 20,
            borderRadius: radii.pill,
            backgroundColor: theme.action,
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          <Text
            style={{ color: theme.onAction, fontSize: 12, fontWeight: "700" }}
          >
            {badge}
          </Text>
        </View>
      ) : null}
    </View>
  );
  const showCover = !!coverUri && failedCover !== coverUri;
  if (shopping)
    return (
      <View
        style={{
          flexDirection: "row",
          alignItems: "center",
          gap: spacing.xs,
          paddingHorizontal: spacing.md,
          paddingTop: spacing.md,
          paddingBottom: spacing.sm,
        }}
      >
        {back}
        {title}
        {actions}
      </View>
    );
  return width < 360 ? (
    <Stack gap="xs">
      <Row alignItems="center" gap="sm">
        {back}
        {title}
      </Row>
      {actions}
    </Stack>
  ) : (
    <Row alignItems="center" gap="xs">
      {back}
      {title}
      {actions}
    </Row>
  );
}

export function StorefrontSurface({
  appearance,
  children,
  shopping = false,
}: {
  appearance?: StoreAppearance;
  children: ReactNode;
  shopping?: boolean;
}) {
  const theme = useDesignTheme();
  const { width } = useWindowDimensions();
  if (shopping)
    return (
      <View
        style={{
          backgroundColor: theme.brandDeep,
          borderTopLeftRadius: width < 600 ? 0 : radii.panel,
          borderTopRightRadius: width < 600 ? 0 : radii.panel,
          borderBottomLeftRadius: 0,
          borderBottomRightRadius: 0,
          overflow: "hidden",
        }}
      >
        {children}
      </View>
    );
  return (
    <View
      style={{
        backgroundColor:
          appearance?.template === "featured" ? appearance.accent : theme.brand,
        borderRadius: radii.panel,
        padding: spacing.md,
        gap: spacing.sm,
      }}
    >
      {children}
    </View>
  );
}
