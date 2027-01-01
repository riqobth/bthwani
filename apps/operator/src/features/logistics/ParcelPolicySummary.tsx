import {Space, Tag, Typography} from 'antd';
import type {ParcelPolicy} from '@bthwani/api-client';
import type {parcelItems, parcelSizes, parcelReturnReasons} from './parcel-policy-state';

type Item = typeof parcelItems[number];
type Size = typeof parcelSizes[number];
type Reason = typeof parcelReturnReasons[number];
export const itemLabels: Record<Item,string> = {
  documents:'وثائق', food:'طعام', electronics:'إلكترونيات', clothing:'ملابس', other:'أخرى',
};
export const sizeLabels: Record<Size,string> = {
  small:'صغير', medium:'متوسط', large:'كبير', oversized:'كبير جدًا',
};
export const reasonLabels: Record<Reason,string> = {
  recipient_unavailable:'المستلم غير متاح', invalid_address:'العنوان غير صالح',
  recipient_refused:'رفض المستلم', damaged:'تلف الغرض', other:'أخرى',
};
export function ParcelPolicySummary({policy}:{policy:Pick<ParcelPolicy,'allowedItemTypes'|'allowedSizeClasses'|'maxWeightGrams'|'allowFragile'|'returnReasons'>}){
  return <Space orientation="vertical" size="small">
    <Typography.Text>الأنواع المسموحة {policy.allowedItemTypes.map(x=><Tag key={x}>{itemLabels[x]}</Tag>)}</Typography.Text>
    <Typography.Text>الأحجام المسموحة {policy.allowedSizeClasses.map(x=><Tag key={x}>{sizeLabels[x]}</Tag>)}</Typography.Text>
    <Typography.Text>الوزن الأقصى {policy.maxWeightGrams/1000} كجم</Typography.Text>
    <Typography.Text>الشحنات القابلة للكسر {policy.allowFragile?'مسموحة':'غير مسموحة'}</Typography.Text>
    <Typography.Text>أسباب الإرجاع {policy.returnReasons.length
      ?policy.returnReasons.map(x=><Tag key={x}>{reasonLabels[x]}</Tag>):'لا توجد أسباب مسموحة'}</Typography.Text>
  </Space>;
}
