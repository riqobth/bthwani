import type {ReactNode} from 'react';
import {View} from 'react-native';
import {elevation,radii,spacing,themes} from '@bthwani/design-system';
import {useDesignTheme} from '../theme/provider';

/** Opaque fallback for platforms without a qualified glass effect. */
export function FrostedNavigation({children,transparent=false}:{children:ReactNode;transparent?:boolean}){
 const t=useDesignTheme();
 return <View style={[elevation.floating,{backgroundColor:transparent?themes.dark.glassSurface:t.surface,borderColor:transparent?themes.dark.glassBorder:t.glassBorder,
  borderWidth:1,borderRadius:radii.panel,padding:spacing.xs}]}>{children}</View>;
}
