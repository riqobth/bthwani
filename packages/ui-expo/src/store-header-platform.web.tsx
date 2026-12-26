import {StoreHeaderWeb} from '@bthwani/brand/store-header-web';
import type {StoreAppearance} from '@bthwani/api-client';
import {useDesignTypography} from './theme/provider';

export function StoreHeader(props:{name:string;subtitle:string;appearance:StoreAppearance;logoUri?:string;logoAlt?:string}){
 const typeStyle=useDesignTypography();
 const title=typeStyle('section'),body=typeStyle('body');
 return <StoreHeaderWeb {...props} titleFont={'fontFamily' in title?title.fontFamily:undefined}
  bodyFont={'fontFamily' in body?body.fontFamily:undefined}/>;
}
