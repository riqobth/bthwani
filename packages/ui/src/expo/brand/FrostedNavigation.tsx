import type {ReactNode} from 'react';
import {View} from 'react-native';
import {elevation,radii,spacing} from '@bthwani/design-system';
import {useDesignTheme} from '../theme/provider';

/** Opaque fallback for platforms without a qualified glass effect. */
export function FrostedNavigation({children}:{children:ReactNode}){
 const t=useDesignTheme();
 return <View style={[elevation.floating,{backgroundColor:t.surface,borderColor:t.glassBorder,
  borderWidth:1,borderRadius:radii.panel,padding:spacing.xs}]}>{children}</View>;
}
