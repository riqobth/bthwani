import type { DraftProfile } from '@bthwani/api-client';

export const setupSteps = ['identity', 'category', 'location', 'review'] as const;
export type SetupStep = typeof setupSteps[number];
export type StoreActivity = 'stores' | 'reservations';

export function firstSetupStep(profile: DraftProfile): SetupStep {
 if (!profile.name.trim()) return 'identity';
 if (!profile.categoryId) return 'category';
 if (!profile.city.trim() || !profile.address.trim()) return 'location';
 return 'review';
}

export function canContinueSetup(step: SetupStep, profile: DraftProfile, activeCategoryIds: readonly number[]): boolean {
 switch (step) {
  case 'identity': return !!profile.name.trim();
  case 'category': return !!profile.categoryId && activeCategoryIds.includes(profile.categoryId);
  case 'location': return !!profile.city.trim() && !!profile.address.trim();
  case 'review': return !!profile.name.trim() && !!profile.categoryId &&
   activeCategoryIds.includes(profile.categoryId) && !!profile.city.trim() && !!profile.address.trim();
 }
}
