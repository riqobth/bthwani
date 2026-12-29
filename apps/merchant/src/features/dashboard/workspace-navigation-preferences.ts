export type NavigationPreferences = {collapsed: boolean; pinned: string[]};

export function navigationPreferenceKey(personId: number): string {
 if (!Number.isSafeInteger(personId) || personId <= 0) throw Error('Invalid account');
 return 'bthwani.merchant.workspace-navigation.v1.' + personId;
}

export function parseNavigationPreferences(raw: string | null, sections: readonly string[]): NavigationPreferences {
 const defaults = {collapsed: false, pinned: []};
 if (!raw) return defaults;
 try {
  const value = JSON.parse(raw) as Partial<NavigationPreferences> | null;
  if (!value || typeof value !== 'object') return defaults;
  return {
   collapsed: value.collapsed === true,
   pinned: Array.isArray(value.pinned) ? [...new Set(value.pinned.filter(id => typeof id === 'string' && sections.includes(id)))] : [],
  };
 } catch { return defaults; }
}

export function togglePinnedSection(preferences: NavigationPreferences, section: string): NavigationPreferences {
 return {...preferences, pinned: preferences.pinned.includes(section)
  ? preferences.pinned.filter(id => id !== section) : [...preferences.pinned, section]};
}
