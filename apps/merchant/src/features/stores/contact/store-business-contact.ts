export type ContactValues = {
  contactOnly: boolean;
  phone: string | null;
  whatsapp: string | null;
};
export type ContactCommand = ContactValues & { requestId: string; revision: string };

export const validBusinessNumber = (value: string | null): boolean =>
  value === null || /^\+[1-9][0-9]{7,14}$/.test(value);

export function validContactCommand(value: unknown): value is ContactCommand {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const c = value as Partial<ContactCommand>;
  return Object.keys(c).length === 5 && typeof c.requestId === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(c.requestId) &&
    c.requestId !== '00000000-0000-0000-0000-000000000000' &&
    typeof c.revision === 'string' && /^(0|[1-9][0-9]{0,18})$/.test(c.revision) &&
    BigInt(c.revision) <= 9007199254740990n &&
    typeof c.contactOnly === 'boolean' &&
    (c.phone === null || typeof c.phone === 'string' && validBusinessNumber(c.phone)) &&
    (c.whatsapp === null || typeof c.whatsapp === 'string' && validBusinessNumber(c.whatsapp));
}

export function sameContact(a: ContactValues, b: ContactValues): boolean {
  return a.contactOnly === b.contactOnly && a.phone === b.phone && a.whatsapp === b.whatsapp;
}
