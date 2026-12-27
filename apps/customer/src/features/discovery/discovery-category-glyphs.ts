import type {ComponentProps} from 'react';
import type MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import type {BuiltinDiscoveryCategoryIcon,BuiltinProductCategoryIcon} from '@bthwani/api-client';

export const discoveryCategoryGlyphs:Record<Exclude<BuiltinDiscoveryCategoryIcon,BuiltinProductCategoryIcon>,
 ComponentProps<typeof MaterialCommunityIcons>['name']>={
 restaurant:'silverware-fork-knife',produce:'food-apple',meat:'food-drumstick',
 pharmacy:'medical-bag',bakery:'food-croissant',perfume:'spray',clothing:'hanger',
 electronics:'devices',groceries:'cart-outline',stationery:'pencil-ruler',household:'home-outline',
 parcel:'package-variant-closed',ride:'car-outline',cleaning:'spray-bottle',
 accessories:'watch-variant',honey:'bee',
};
