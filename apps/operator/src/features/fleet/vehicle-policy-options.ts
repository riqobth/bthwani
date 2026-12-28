import type {AssignmentDocumentType, VehicleServicePolicyRules, VehicleServicePolicyService} from '@bthwani/api-client';

export const vehicleServiceLabels: Record<VehicleServicePolicyService, string> = {
  store: 'توصيل المتاجر', ride: 'نقل الركاب', parcel: 'وصل لي', shopping: 'التسوق العالمي',
};
export const vehicleServices = Object.keys(vehicleServiceLabels) as VehicleServicePolicyService[];

type RideClass = keyof NonNullable<VehicleServicePolicyRules["rideClasses"]>;
export const vehicles = [
  { value: "bicycle", label: "دراجة" },
  { value: "motorcycle", label: "دراجة نارية" },
  { value: "car", label: "سيارة" },
  { value: "van", label: "فان" },
];
export const documents: { value: AssignmentDocumentType; label: string }[] = [
  { value: "driver_license", label: "رخصة القيادة" },
  { value: "vehicle_registration", label: "تسجيل المركبة" },
  { value: "insurance", label: "التأمين" },
];
export const expiryOptions = [
  { value: "ignore", label: "دون شرط انتهاء" },
  { value: "inclusive", label: "صالح حتى يوم الانتهاء" },
  { value: "exclusive", label: "ينتهي قبل يوم الانتهاء" },
];
export const classes: { value: RideClass; label: string }[] = [
  { value: "economy", label: "اقتصادية" },
  { value: "comfort", label: "مريحة" },
  { value: "motorcycle", label: "دراجة نارية" },
];

// Ride eligibility requires both the service and class to allow the vehicle.
export function allowedRideClassVehicles(rules: VehicleServicePolicyRules, rideClass: RideClass) {
  return (rules.rideClasses?.[rideClass] ?? []).filter(type => rules.vehicleTypes.includes(type));
}
