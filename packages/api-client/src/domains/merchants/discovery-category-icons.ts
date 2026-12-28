import type {DiscoveryCategoryIcon,BuiltinDiscoveryCategoryIcon} from './contracts';
import {productCategoryIcons,isProductCategoryIcon,isBuiltinProductCategoryIcon} from '../catalog/product-category-tree';

export const discoveryVerticalIcons=[
 'restaurant','produce','meat','pharmacy','bakery','perfume','clothing','electronics',
 'groceries','stationery','household','parcel','ride','cleaning','accessories','honey',
] as const satisfies readonly DiscoveryCategoryIcon[];
export const discoveryCategoryIcons:readonly BuiltinDiscoveryCategoryIcon[]=[...productCategoryIcons,...discoveryVerticalIcons];
export function isDiscoveryCategoryIcon(value:unknown):value is DiscoveryCategoryIcon{
 return isProductCategoryIcon(value)||discoveryVerticalIcons.some(icon=>icon===value);
}

export function isBuiltinDiscoveryCategoryIcon(value:unknown):value is BuiltinDiscoveryCategoryIcon{
 return isBuiltinProductCategoryIcon(value)||discoveryVerticalIcons.some(icon=>icon===value);
}
