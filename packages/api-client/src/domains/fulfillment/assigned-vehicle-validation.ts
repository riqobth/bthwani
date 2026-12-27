import type {AssignedVehicle} from './contracts';
import { ServiceError } from '../../service-error';
import { record, trimmedText } from '../../validation/primitives';

export function parseAssignedVehicle(value: unknown): AssignedVehicle | undefined {
  if (value === undefined) return undefined;
  if (!record(value) || Array.isArray(value) || Object.keys(value).length !== 4 ||
    typeof value.vehicleType !== 'string' || !['bicycle','motorcycle','car','van'].includes(value.vehicleType)) {
    throw new ServiceError(503);
  }
  return {
    vehicleType: value.vehicleType as AssignedVehicle['vehicleType'],
    plateNumber: trimmedText(value.plateNumber, 32, 503),
    makeModel: trimmedText(value.makeModel, 80, 503),
    color: trimmedText(value.color, 40, 503),
  };
}
