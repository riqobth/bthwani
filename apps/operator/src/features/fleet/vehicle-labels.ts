import type { RegisteredVehicle } from "@bthwani/api-client";

export const vehicleTypeLabels: Record<RegisteredVehicle["vehicleType"], string> = {
  bicycle: "دراجة هوائية",
  motorcycle: "دراجة نارية",
  car: "سيارة",
  van: "فان توصيل",
};
