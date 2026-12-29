// A 256-bit secret encoded as unpadded base64url. Never persist this value.
export const validStaffInvitationToken = (value: unknown): value is string =>
  typeof value === "string" && /^[A-Za-z0-9_-]{43}$/.test(value);
