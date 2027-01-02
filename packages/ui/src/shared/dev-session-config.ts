function loopback(value: string | undefined) {
  if (!value) return null;
  try {
    const url = new URL(value);
    return url.protocol === "http:" &&
      url.hostname === "127.0.0.1" &&
      url.port &&
      url.port !== "0" &&
      (value === url.origin || value === url.origin + "/")
      ? url.origin
      : null;
  } catch {
    return null;
  }
}

export function nativeDevelopmentScope(
  development: boolean,
  platform: string,
  api: string | undefined,
  identity: string | undefined,
) {
  if (!development || (platform !== "android" && platform !== "ios"))
    return null;
  const owner = loopback(api),
    provider = loopback(identity);
  return owner && provider ? JSON.stringify([owner, provider]) : null;
}

function validSyntheticAccount(
  role: string,
  configuredRole: string | undefined,
  identifier: string | undefined,
  password: string | undefined,
) {
  return configuredRole === role &&
    identifier?.startsWith(`${role}-`) &&
    identifier.endsWith("@example.invalid") &&
    password &&
    /^[a-f0-9]{32,64}$/.test(password)
    ? { identifier, password }
    : null;
}

export function developmentCredentials(
  development: boolean,
  platform: string,
  api: string | undefined,
  identity: string | undefined,
  webOrigin: string | undefined,
  role: string,
  configuredRole: string | undefined,
  identifier: string | undefined,
  password: string | undefined,
) {
  if (!development) return null;
  if (platform === "web") {
    let local = false;
    try {
      const url = new URL(webOrigin ?? "");
      local =
        url.protocol === "http:" &&
        (url.hostname === "localhost" ||
          url.hostname === "127.0.0.1" ||
          url.hostname.endsWith(".localhost"));
    } catch {}
    return local
      ? validSyntheticAccount(role, configuredRole, identifier, password)
      : null;
  }
  if (!nativeDevelopmentScope(true, platform, api, identity)) return null;
  return validSyntheticAccount(role, configuredRole, identifier, password);
}

export function operatorDevelopmentCredentials(
  development: boolean,
  webOrigin: string,
  configuredRole: string | undefined,
  identifier: string | undefined,
  password: string | undefined,
) {
  if (!development) return null;
  let local = false;
  try {
    const url = new URL(webOrigin);
    local =
      url.protocol === "http:" &&
      (url.hostname === "localhost" ||
        url.hostname === "127.0.0.1" ||
        url.hostname.endsWith(".localhost"));
  } catch {}
  return local
    ? validSyntheticAccount("operator", configuredRole, identifier, password)
    : null;
}
