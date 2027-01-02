export type ClassifiedContactMethod = "phone" | "sms" | "whatsapp";

export function classifiedContactTarget(
  method: string,
  rawPhone: string,
): string | null {
  const phone = rawPhone.replace(/[\s().-]/g, "");
  if (!/^\+[1-9]\d{7,14}$/.test(phone)) return null;

  switch (method) {
    case "phone":
      return `tel:${phone}`;
    case "sms":
      return `sms:${phone}`;
    case "whatsapp":
      return `https://wa.me/${phone.slice(1)}`;
    default:
      return null;
  }
}
