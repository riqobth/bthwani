import {integer} from '../feasibility/study-integer.ts';

export const listingCategories = ['goods', 'vehicles', 'property', 'services'] as const;
export type ListingCategory = typeof listingCategories[number];
type ListingInput = { title: string; category: ListingCategory; city: string };
export type Listing = ListingInput & {
  state: 'draft' | 'pending' | 'published' | 'rejected' | 'expired';
  expiresDay: number;
  inquiries: number;
};
export type ListingAction = 'submit' | 'approve' | 'reject' | 'inquire' | 'expire';

export function createListing(input: ListingInput, expiresDay: number): Listing {
  const title = input.title.trim();
  const city = input.city.trim();
  integer(expiresDay, 1, 365);
  if (title.length < 5 || title.length > 100 || city.length < 2 || city.length > 60
    || !listingCategories.includes(input.category)) throw new Error('أكمل العنوان والفئة والمدينة ضمن الحدود');
  return { title, city, category: input.category, state: 'draft', expiresDay, inquiries: 0 };
}

export function changeListing(listing: Listing, action: ListingAction, day: number): Listing {
  integer(day, 0, 365);
  if (action === 'submit' && (listing.state === 'draft' || listing.state === 'rejected') && day < listing.expiresDay)
    return { ...listing, state: 'pending' };
  if (action === 'approve' && listing.state === 'pending' && day < listing.expiresDay)
    return { ...listing, state: 'published' };
  if (action === 'reject' && listing.state === 'pending') return { ...listing, state: 'rejected' };
  if (action === 'inquire' && listing.state === 'published' && day < listing.expiresDay)
    return { ...listing, inquiries: listing.inquiries + 1 };
  if (action === 'expire' && listing.state === 'published' && day >= listing.expiresDay)
    return { ...listing, state: 'expired' };
  throw new Error('الإجراء غير متاح في الحالة الحالية');
}
