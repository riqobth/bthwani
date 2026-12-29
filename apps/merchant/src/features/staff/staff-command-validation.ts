import type { StaffRole } from "@bthwani/api-client";

export type StaffCommand =
  | {
      kind: "invite";
      requestId: string;
      role: StaffRole;
      invitationSeconds: number;
      accessSeconds: number;
    }
  | {
      kind: "revoke";
      requestId: string;
      invitationId: string;
      expectedRevision: number;
    }
  | {
      kind: "claim";
      requestId: string;
      expectedRevision: number;
      accept: boolean;
    };

const uuid = (v: unknown) =>
  typeof v === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
const integer = (v: unknown, min: number, max = Number.MAX_SAFE_INTEGER) =>
  typeof v === "number" && Number.isSafeInteger(v) && v >= min && v <= max;
export function validStaffCommand(v: unknown): v is StaffCommand {
  if (!v || typeof v !== "object") return false;
  const c = v as Record<string, unknown>;
  if (!uuid(c.requestId)) return false;
  if (c.kind === "invite")
    return (
      Object.keys(c).length === 5 &&
      typeof c.role === "string" &&
      ["manager", "orders", "catalog"].includes(c.role) &&
      integer(c.invitationSeconds, 60, 2592000) &&
      integer(c.accessSeconds, 60, 31536000)
    );
  if (c.kind === "revoke")
    return (
      Object.keys(c).length === 4 &&
      uuid(c.invitationId) &&
      integer(c.expectedRevision, 1)
    );
  if (c.kind === "claim")
    return (
      Object.keys(c).length === 4 &&
      integer(c.expectedRevision, 1) &&
      typeof c.accept === "boolean"
    );
  return false;
}
