export type StaffOrderAction = "accept" | "reject" | "mark_ready" | "complete";
export type StaffOrderCommand = {
  requestId: string;
  action: StaffOrderAction;
  revision: string;
};
export function validStaffOrderCommand(
  value: unknown,
): value is StaffOrderCommand {
  if (!value || typeof value !== "object") return false;
  const v = value as Partial<StaffOrderCommand>;
  return (
    Object.keys(v).length === 3 &&
    typeof v.requestId === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(
      v.requestId,
    ) &&
    typeof v.action === "string" &&
    ["accept", "reject", "mark_ready", "complete"].includes(v.action) &&
    typeof v.revision === "string" &&
    /^[1-9][0-9]{0,18}$/.test(v.revision)
  );
}
export function observedOrderOutcome(status: string, action: StaffOrderAction) {
  const expected = {
    accept: "accepted",
    reject: "rejected",
    mark_ready: "ready",
    complete: "completed",
  } as const;
  return status === expected[action];
}
