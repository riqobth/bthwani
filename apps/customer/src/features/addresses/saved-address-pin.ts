import { trimTrailingZeros, type CustomerAddress } from "@bthwani/api-client";

export function savedAddressPin(address: CustomerAddress): [string, string] {
  const { latitude, longitude } = address;
  if (
    typeof latitude !== "number" ||
    typeof longitude !== "number" ||
    !Number.isFinite(latitude) ||
    !Number.isFinite(longitude) ||
    Math.abs(latitude) > 90 ||
    Math.abs(longitude) > 180
  )
    return ["", ""];
  const coordinate = (value: number) => {
    const [whole, raw = ""] = value.toFixed(7).split(".");
    const fraction = trimTrailingZeros(raw);
    return whole + (fraction ? "." + fraction : "");
  };
  return [coordinate(latitude), coordinate(longitude)];
}
