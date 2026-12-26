import type {DiscoveryCategoryIcon} from './contracts';
import {productCategoryIcons,isProductCategoryIcon} from './product-category-tree';

export const discoveryVerticalIcons=[
 'restaurant','produce','meat','pharmacy','bakery','perfume','clothing','electronics',
 'groceries','stationery','household','parcel','ride','cleaning','accessories','honey',
] as const satisfies readonly DiscoveryCategoryIcon[];
export const discoveryCategoryIcons:readonly DiscoveryCategoryIcon[]=[...productCategoryIcons,...discoveryVerticalIcons];
export function isDiscoveryCategoryIcon(value:unknown):value is DiscoveryCategoryIcon{
 return isProductCategoryIcon(value)||discoveryVerticalIcons.some(icon=>icon===value);
}
