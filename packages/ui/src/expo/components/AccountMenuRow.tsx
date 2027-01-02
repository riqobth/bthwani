import type { ComponentProps, ReactNode } from 'react';
import Feather from '@expo/vector-icons/Feather';
import { Pressable, Text, View } from 'react-native';
import { radii, spacing } from '@bthwani/design-system';
import { useDesignTheme, useDesignTypography } from '../theme/provider';

/** Uses React Native primitives so it stays safe inside @expo/ui BottomSheet without nesting Host views on Android. */
export function AccountMenuRow({
  label,
  description,
  icon,
  onPress,
  disabled = false,
  selected = false,
  grouped = false,
  trailing,
}: {
  label: string;
  description?: string;
  icon: ComponentProps<typeof Feather>['name'];
  onPress: () => void;
  disabled?: boolean;
  selected?: boolean;
  grouped?: boolean;
  trailing?: ReactNode;
}) {
  const theme = useDesignTheme();
  const typeStyle = useDesignTypography();
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={description ? `${label}، ${description}` : label}
      accessibilityState={{ disabled, selected }}
      disabled={disabled}
      onPress={disabled ? undefined : onPress}
      style={({ pressed }) => ({
        width: '100%',
        minHeight: grouped ? 60 : 52,
        flexDirection: 'row',
        alignItems: 'center',
        gap: spacing.md,
        backgroundColor: selected || pressed ? theme.tint : grouped ? 'transparent' : theme.surface,
        borderColor: selected ? theme.accent : theme.border,
        borderWidth: grouped ? 0 : 1,
        borderRadius: grouped ? 0 : radii.control,
        paddingHorizontal: spacing.lg,
        paddingVertical: spacing.md,
        opacity: disabled ? 0.5 : 1,
      })}
    >
      <View
        aria-hidden
        accessibilityElementsHidden
        importantForAccessibility="no-hide-descendants"
        style={{
          width: 38,
          height: 38,
          alignItems: 'center',
          justifyContent: 'center',
          backgroundColor: selected ? theme.accent : theme.tint,
          borderRadius: radii.control,
        }}
      >
        <Feather
          name={icon}
          size={18}
          color={selected ? theme.onAction : theme.accent}
          accessible={false}
        />
      </View>
      <View style={{ flex: 1, gap: 2 }}>
        <Text style={{ ...typeStyle('strong'), color: theme.text }}>
          {label}
        </Text>
        {description ? (
          <Text style={{ ...typeStyle('caption'), color: theme.muted }}>
            {description}
          </Text>
        ) : null}
      </View>
      {trailing ?? (
        <View
          aria-hidden
          accessibilityElementsHidden
          importantForAccessibility="no-hide-descendants"
        >
          <Feather
            name={selected ? 'check' : 'chevron-left'}
            size={18}
            color={theme.muted}
            accessible={false}
          />
        </View>
      )}
    </Pressable>
  );
}
