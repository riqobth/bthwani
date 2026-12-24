import { ServiceError, type Session, type productClient } from '@bthwani/api-client';

export type VehicleAssignmentBinding = {
  vehicleId: number;
  selectionRevision: number;
  identityRevision: number;
};

/**
 * Resolves the explicit vehicle binding required when the assignment gate is active.
 * While inactive, returns undefined so legacy transitions continue unchanged.
 */
export async function resolveAssignmentBinding(
  client: ReturnType<typeof productClient>,
  session: Session,
): Promise<VehicleAssignmentBinding | undefined> {
  const ctx = await client.captainVehicleAssignmentContext(session);
  if (!ctx.active) return undefined;
  if (
    ctx.selection.vehicleId === null ||
    ctx.identityRevision === null ||
    ctx.selection.revision < 1
  ) {
    throw new ServiceError(409);
  }
  return {
    vehicleId: ctx.selection.vehicleId,
    selectionRevision: ctx.selection.revision,
    identityRevision: ctx.identityRevision,
  };
}
