import type { OperatorCaptainVehicle } from "@bthwani/api-client";

export const vehicleTypeLabels: Record<OperatorCaptainVehicle["vehicleType"], string> = {
  bicycle: "دراجة هوائية",
  motorcycle: "دراجة نارية",
  car: "سيارة",
  van: "فان توصيل",
};
