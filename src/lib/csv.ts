/** Escape a CSV field per RFC 4180, plus formula-injection protection. */
export function csvEscape(value: string): string {
  // Excel (and LibreOffice) ignore leading whitespace and control
  // characters, so " =1+2" is still executed as a formula. Strip them
  // before checking the prefix so leading whitespace can't hide a formula
  // marker.
  const trimmed = value.replace(/^[\s\uFEFF\x00-\x1F]+/, "");
  const dangerous = /^[=+\-@]/.test(trimmed);
  const needsQuotes =
    value.includes(",") ||
    value.includes('"') ||
    value.includes("\n") ||
    value.includes("\r") ||
    dangerous;
  if (!needsQuotes) return value;
  // Prefix dangerous leading chars with a tab so spreadsheet apps treat the
  // cell as text, not a formula.
  const safe = dangerous ? "\t" + value : value;
  return `"${safe.replace(/"/g, '""')}"`;
}
