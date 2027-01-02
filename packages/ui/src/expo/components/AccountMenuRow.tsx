import type { ComponentProps } from 'react';
import Feather from '@expo/vector-icons/Feather';
import { Pressable, Text, View } from 'react-native';
import { radii, spacing } from '@bthwani/design-system';
import { useDesignTheme, useDesignTypography } from '../theme/provider';

/** Uses React Native primitives so it stays safe inside @expo/ui BottomSheet without nesting Host views on Android. */
export function AccountMenuRow({
  label,
  icon,
  onPress,
  disabled = false,
  selected = false,
}: {
  label: string;
  icon: ComponentProps<typeof Feather>['name'];
  onPress: () => void;
  disabled?: boolean;
  selected?: boolean;
}) {
  const theme = useDesignTheme();
  const typeStyle = useDesignTypography();
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      accessibilityState={{ disabled, selected }}
      disabled={disabled}
      onPress={disabled ? undefined : onPress}
      style={({ pressed }) => ({
        width: '100%',
        minHeight: 52,
        flexDirection: 'row',
        alignItems: 'center',
        gap: spacing.md,
        backgroundColor: selected || pressed ? theme.tint : theme.surface,
        borderColor: selected ? theme.accent : theme.border,
        borderWidth: 1,
        borderRadius: radii.control,
        paddingHorizontal: spacing.md,
        paddingVertical: spacing.sm,
        opacity: disabled ? 0.5 : 1,
      })}
    >
      <View
        aria-hidden
        accessibilityElementsHidden
        importantForAccessibility="no-hide-descendants"
        style={{
          width: 36,
          height: 36,
          alignItems: 'center',
          justifyContent: 'center',
          backgroundColor: theme.tint,
          borderRadius: radii.control,
        }}
      >
        <Feather name={icon} size={18} color={theme.accent} accessible={false} />
      </View>
      <Text style={{ ...typeStyle('strong'), color: theme.text, flex: 1 }}>
        {label}
      </Text>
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
    </Pressable>
  );
}
