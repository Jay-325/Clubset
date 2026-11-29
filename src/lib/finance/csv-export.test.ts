import { describe, expect, test } from "vitest";

import { duesToCsv, transactionsToCsv } from "./csv-export";
import type { DuesRow, TransactionRow } from "@/lib/types/database";

// ---------------------------------------------------------------------------
// transactionsToCsv tests
// ---------------------------------------------------------------------------

describe("transactionsToCsv", () => {
  test("empty dataset returns header-only CSV", () => {
    expect(transactionsToCsv([])).toBe("Date,Type,Category,Description,Amount,Voided");
  });

  test("formats a single active transaction", () => {
    const tx: TransactionRow = {
      id: "tx-1",
      club_id: "club-1",
      created_by: "user-1",
      type: "expense",
      amount: 25.5,
      category: "Supplies",
      description: "Notebooks & pens",
      occurred_on: "2026-11-20",
      created_at: "2026-11-20T10:00:00Z",
      updated_at: "2026-11-20T10:00:00Z",
      voided_at: null,
      voided_by: null,
      void_reason: null,
    };

    const csv = transactionsToCsv([tx]);
    const lines = csv.split("\n");

    expect(lines[0]).toBe("Date,Type,Category,Description,Amount,Voided");
    expect(lines[1]).toBe("2026-11-20,expense,Supplies,Notebooks & pens,25.50,No");
  });

  test("escapes commas in description", () => {
    const tx: TransactionRow = {
      id: "tx-1",
      club_id: "club-1",
      created_by: "user-1",
      type: "income",
      amount: 100,
      category: "Dues",
      description: "Fall dues, collected",
      occurred_on: "2026-11-20",
      created_at: "2026-11-20T10:00:00Z",
      updated_at: "2026-11-20T10:00:00Z",
      voided_at: null,
      voided_by: null,
      void_reason: null,
    };

    const csv = transactionsToCsv([tx]);
    expect(csv).toContain('"Fall dues, collected"');
  });

  test("escapes formula-injection prefixes in description", () => {
    const tx: TransactionRow = {
      id: "tx-1",
      club_id: "club-1",
      created_by: "user-1",
      type: "expense",
      amount: 10,
      category: "Supplies",
      description: "=1+2 malicious formula",
      occurred_on: "2026-11-20",
      created_at: "2026-11-20T10:00:00Z",
      updated_at: "2026-11-20T10:00:00Z",
      voided_at: null,
      voided_by: null,
      void_reason: null,
    };

    const csv = transactionsToCsv([tx]);
    expect(csv).toContain('"\t=1+2 malicious formula"');
  });

  test("marks voided transactions as Yes", () => {
    const tx: TransactionRow = {
      id: "tx-1",
      club_id: "club-1",
      created_by: "user-1",
      type: "expense",
      amount: 50,
      category: "Supplies",
      description: "Old expense",
      occurred_on: "2026-11-01",
      created_at: "2026-11-01T10:00:00Z",
      updated_at: "2026-11-28T10:00:00Z",
      voided_at: "2026-11-28T10:00:00Z",
      voided_by: "user-1",
      void_reason: "Duplicate",
    };

    const csv = transactionsToCsv([tx]);
    expect(csv).toContain("Yes");
  });

  test("formats amounts with two decimals", () => {
    const tx: TransactionRow = {
      id: "tx-1",
      club_id: "club-1",
      created_by: "user-1",
      type: "income",
      amount: 5,
      category: "Dues",
      description: "Dues",
      occurred_on: "2026-11-20",
      created_at: "2026-11-20T10:00:00Z",
      updated_at: "2026-11-20T10:00:00Z",
      voided_at: null,
      voided_by: null,
      void_reason: null,
    };

    const csv = transactionsToCsv([tx]);
    expect(csv).toContain("5.00");
  });
});

// ---------------------------------------------------------------------------
// duesToCsv tests
// ---------------------------------------------------------------------------

describe("duesToCsv", () => {
  test("empty dataset returns header-only CSV", () => {
    expect(duesToCsv([])).toBe("Member,Amount,Status,Due Date,Paid Date");
  });

  test("formats a single unpaid dues record", () => {
    const d: DuesRow & { profile?: { full_name?: string | null } } = {
      id: "dues-1",
      club_id: "club-1",
      user_id: "user-1",
      amount: 25,
      status: "not_paid",
      due_date: "2026-12-01",
      transaction_id: null,
      marked_paid_by: null,
      paid_at: null,
      updated_at: "2026-11-20T10:00:00Z",
      profile: { full_name: "Jane Doe" },
    };

    const csv = duesToCsv([d]);
    const lines = csv.split("\n");

    expect(lines[0]).toBe("Member,Amount,Status,Due Date,Paid Date");
    expect(lines[1]).toBe("Jane Doe,25.00,not_paid,2026-12-01,");
  });

  test("formats a paid dues record with paid date", () => {
    const d: DuesRow & { profile?: { full_name?: string | null } } = {
      id: "dues-1",
      club_id: "club-1",
      user_id: "user-1",
      amount: 25,
      status: "paid",
      due_date: "2026-12-01",
      transaction_id: "tx-1",
      marked_paid_by: "user-2",
      paid_at: "2026-11-15T10:00:00Z",
      updated_at: "2026-11-20T10:00:00Z",
      profile: { full_name: "John Smith" },
    };

    const csv = duesToCsv([d]);
    expect(csv).toContain("John Smith,25.00,paid,2026-12-01,2026-11-15T10:00:00Z");
  });

  test("uses 'Member' when profile name is missing", () => {
    const d: DuesRow & { profile?: { full_name?: string | null } } = {
      id: "dues-1",
      club_id: "club-1",
      user_id: "user-1",
      amount: 25,
      status: "unknown",
      due_date: null,
      transaction_id: null,
      marked_paid_by: null,
      paid_at: null,
      updated_at: "2026-11-20T10:00:00Z",
    };

    const csv = duesToCsv([d]);
    expect(csv).toContain("Member,25.00,unknown,,");
  });

  test("escapes commas in member names", () => {
    const d: DuesRow & { profile?: { full_name?: string | null } } = {
      id: "dues-1",
      club_id: "club-1",
      user_id: "user-1",
      amount: 25,
      status: "unknown",
      due_date: null,
      transaction_id: null,
      marked_paid_by: null,
      paid_at: null,
      updated_at: "2026-11-20T10:00:00Z",
      profile: { full_name: "Doe, John" },
    };

    const csv = duesToCsv([d]);
    expect(csv).toContain('"Doe, John"');
  });
});
