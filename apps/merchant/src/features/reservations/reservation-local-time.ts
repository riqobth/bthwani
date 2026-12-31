export function localTimeToUtc(value: string, timeZone: string): string | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(value);
  if (!match) return null;
  const [, yearText, monthText, dayText, hourText, minuteText] = match;
  const year = Number(yearText),
    month = Number(monthText),
    day = Number(dayText),
    hour = Number(hourText),
    minute = Number(minuteText);
  const wallTime = Date.UTC(year, month - 1, day, hour, minute);
  const normalized = new Date(wallTime);
  if (
    normalized.getUTCFullYear() !== year ||
    normalized.getUTCMonth() + 1 !== month ||
    normalized.getUTCDate() !== day ||
    hour > 23 ||
    minute > 59
  )
    return null;
  try {
    const formatter = new Intl.DateTimeFormat("en-CA", {
      timeZone,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
    });
    let instant = wallTime;
    for (let attempt = 0; attempt < 4; attempt += 1) {
      const parts = Object.fromEntries(
        formatter
          .formatToParts(new Date(instant))
          .map((part) => [part.type, part.value]),
      );
      const represented = Date.UTC(
        Number(parts.year),
        Number(parts.month) - 1,
        Number(parts.day),
        Number(parts.hour),
        Number(parts.minute),
      );
      const next = wallTime - (represented - instant);
      if (next === instant) break;
      instant = next;
    }
    const finalParts = Object.fromEntries(
      formatter
        .formatToParts(new Date(instant))
        .map((part) => [part.type, part.value]),
    );
    if (
      Number(finalParts.year) !== year ||
      Number(finalParts.month) !== month ||
      Number(finalParts.day) !== day ||
      Number(finalParts.hour) !== hour ||
      Number(finalParts.minute) !== minute
    )
      return null;
    return new Date(instant).toISOString().replace(".000Z", "Z");
  } catch {
    return null;
  }
}
