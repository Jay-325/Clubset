/**
 * CSV export for financial records.
 *
 * Builds RFC 4180 CSV strings using the existing csvEscape utility, which
 * provides formula-injection protection (leading = + - @ are tab-prefixed)
 * and proper escaping of commas, quotes, and newlines.
 *
 * These are pure functions: they format data already fetched by the caller.
 * Authorization and club-scoping are enforced by the queries that fetch the
 * data (RLS on transactions/dues), not here.
 */

import { csvEscape } from "@/lib/csv";
import type { DuesRow, TransactionRow } from "@/lib/types/database";

export interface TransactionCsvInput extends TransactionRow {
  voided_at: string | null;
  voided_by: string | null;
  void_reason: string | null;
}

/**
 * Formats transaction rows as CSV. Headers:
 * Date, Type, Category, Description, Amount, Voided
 */
export function transactionsToCsv(transactions: TransactionCsvInput[]): string {
  const headers = ["Date", "Type", "Category", "Description", "Amount", "Voided"];
  const rows = transactions.map((tx) => [
    tx.occurred_on,
    tx.type,
    tx.category,
    tx.description ?? "",
    Number(tx.amount).toFixed(2),
    tx.voided_at ? "Yes" : "No",
  ]);
  return [headers, ...rows].map((fields) => fields.map(csvEscape).join(",")).join("\n");
}

/**
 * Formats dues rows as CSV. Headers:
 * Member, Amount, Status, Due Date, Paid Date
 */
export function duesToCsv(
  dues: Array<DuesRow & { profile?: { full_name?: string | null } }>,
): string {
  const headers = ["Member", "Amount", "Status", "Due Date", "Paid Date"];
  const rows = dues.map((d) => [
    d.profile?.full_name ?? "Member",
    Number(d.amount).toFixed(2),
    d.status,
    d.due_date ?? "",
    d.paid_at ?? "",
  ]);
  return [headers, ...rows].map((fields) => fields.map(csvEscape).join(",")).join("\n");
}
