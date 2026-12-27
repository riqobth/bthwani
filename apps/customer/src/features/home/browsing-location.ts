import type {ActiveServiceArea} from '@bthwani/api-client';

export type ServiceCity=Pick<ActiveServiceArea,'cityId'|'cityName'>;
export type BrowsingLocation=
 | {city:ServiceCity;area?:never;address?:never}
 | {city?:never;area:ActiveServiceArea;address?:{id:number;label:string;scope:string}};

export function serviceCities(areas:ActiveServiceArea[]):ServiceCity[]{
 const cities=new Map<number,ServiceCity>();
 for(const area of areas)if(!cities.has(area.cityId))
  cities.set(area.cityId,{cityId:area.cityId,cityName:area.cityName});
 return [...cities.values()];
}

export function visibleBrowsingLocation(location:BrowsingLocation|null,scope:string|undefined){
 return location&&(!location.address||location.address.scope===scope)?location:null;
}
