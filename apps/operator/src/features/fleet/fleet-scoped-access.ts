export type FleetAccountCheck = "active" | "forbidden" | "unauthorized" | "unconfirmed";

// A failed profile read cannot establish that the account was revoked.
export async function confirmFleetAccount(
  readProfile: () => Promise<{ isOperator: boolean }>,
  isUnauthorized: (error: unknown) => boolean,
): Promise<FleetAccountCheck> {
  try {
    return (await readProfile()).isOperator ? "active" : "forbidden";
  } catch (error) {
    return isUnauthorized(error) ? "unauthorized" : "unconfirmed";
  }
}
