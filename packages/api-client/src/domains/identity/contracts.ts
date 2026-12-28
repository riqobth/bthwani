import type {components} from '../../generated/api.generated';

export type MerchantAccount=components['schemas']['MerchantAccount'];
export type SetMerchantStateInput=components['schemas']['SetMerchantStateInput'];
export type CaptainAccount=components['schemas']['CaptainAccount'];
export type SetCaptainStateInput=components['schemas']['SetCaptainStateInput'];
export type AccountProfile=components['schemas']['AccountProfile'];
export type Session={mode:'native';token:string}|{mode:'browser'};
export type StoreStaffRole=components['schemas']['StoreStaffRole'];
export type StoreStaffGrant=components['schemas']['StoreStaffGrant'];
export type GrantStoreStaffInput=components['schemas']['GrantStoreStaffInput'];
export type RevokeStoreStaffInput=components['schemas']['RevokeStoreStaffInput'];
