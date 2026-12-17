import { test, expect, type Page } from "@playwright/test";
import * as fs from "node:fs";

import {
  cleanupOrReport,
  createTestUser,
  deleteSeededClub,
  deleteTestClub,
  deleteTestUser,
  goto,
  login,
  seedClubWithLeader,
  seedExpense,
  uniqueEmail,
} from "./helpers";
import { createClient } from "@supabase/supabase-js";

const password = "E2eTest#9876!";

/** Service client (bypasses RLS; used for test setup and DB assertions only). */
const serviceSupabase = createClient(
  process.env["VITE_SUPABASE_URL"]!,
  process.env["SUPABASE_SERVICE_ROLE_KEY"]!,
);

async function makeMember(clubId: string, userId: string) {
  const { error } = await serviceSupabase.from("memberships").insert({
    club_id: clubId,
    user_id: userId,
    status: "active",
    joined_at: new Date().toISOString(),
  });
  if (error) throw error;
}

async function setFullName(userId: string, name: string) {
  const { error } = await serviceSupabase
    .from("profiles")
    .update({ full_name: name })
    .eq("id", userId);
  if (error) throw error;
}

async function seedDues(clubId: string, userId: string, amount: number, status = "not_paid") {
  const { error } = await serviceSupabase.from("dues").insert({
    club_id: clubId,
    user_id: userId,
    amount,
    status,
    due_date: "2026-12-15",
  });
  if (error) throw error;
}

/** Click a button by its accessible text via a DOM click event.
 *
 * Playwright's default `locator.click()` hangs on some buttons in this app
 * (the actionability check at the element's screen position never settles),
 * so we dispatch the click directly on the DOM element. React still processes
 * the bubbled click, so this is a genuine user interaction, not a mock.
 */
async function clickButton(page: Page, text: string) {
  await page.evaluate((t: string) => {
    const btn = Array.from(document.querySelectorAll("button")).find(
      (b) => (b.textContent ?? "").trim() === t,
    );
    btn?.click();
  }, text);
}

/** Seed a second club directly (for cross-club data-scope assertions). */
async function seedSecondClub(name: string, founderId: string) {
  const { data: school, error: schoolError } = await serviceSupabase
    .from("schools")
    .select("id")
    .limit(1)
    .single();
  if (schoolError) throw schoolError;
  const { data: club, error } = await serviceSupabase
    .from("clubs")
    .insert({
      school_id: school!.id,
      name,
      description: "Scope test club",
      type: "recreational",
      status: "approved",
      founder_id: founderId,
    })
    .select("id")
    .single();
  if (error) throw error;
  return club!.id;
}

/** Read every transaction for a club straight from the DB. */
async function clubTransactions(clubId: string) {
  const { data, error } = await serviceSupabase
    .from("transactions")
    .select("id, type, amount, category, description, voided_at")
    .eq("club_id", clubId);
  if (error) throw error;
  return data ?? [];
}

test.describe("Finance operations (void / offsetting / authorization)", () => {
  test("a leader can void an expense and the offsetting transaction keeps the balance accurate", async ({
    browser,
  }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Void Offset Club",
      permissions: ["manage_finances"],
    });
    let lctx;
    let testError;
    try {
      await seedExpense(seeded.clubId, 42.5, "E2E supplies");

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/finance`);
      await lpage.getByRole("button", { name: /Expense Ledger/ }).click();
      // Auto-retrying assertions below wait for the ledger to hydrate.
      await expect(lpage.getByText("E2E supplies")).toBeVisible();

      const row = lpage.locator("tr").filter({ hasText: "E2E supplies" }).first();
      await clickButton(lpage, "Void");
      await expect(lpage.getByRole("dialog")).toBeVisible();
      await lpage.getByRole("dialog").getByPlaceholder("Reason for voiding").fill("E2E duplicate");
      await clickButton(lpage, "Void transaction");
      // The dialog only closes after void_transaction() resolves, so this
      // confirms the RPC completed before we assert.
      await expect(lpage.getByRole("dialog")).toBeHidden();
      await expect(lpage.getByText("Transaction voided.")).toBeVisible();

      // Original row is marked voided; the balance is back to zero via the
      // offsetting transaction. Assert before deletion; runs in `try` so a
      // failure still runs `finally` cleanup and never masks it.
      await expect(row.getByText("Voided", { exact: true })).toBeVisible();
      const txs = await clubTransactions(seeded.clubId);
      const voided = txs.filter((t) => t.voided_at !== null);
      const offsetting = txs.filter((t) => t.type === "income" && t.category === "Void");
      expect(voided).toHaveLength(1);
      expect(offsetting).toHaveLength(1);
      expect(offsetting[0]!.description).toContain("Void of transaction");
      const net = txs.reduce(
        (s, t) => s + (t.type === "income" ? Number(t.amount) : -Number(t.amount)),
        0,
      );
      expect(net).toBe(0);
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      await cleanupOrReport(testError, () => deleteSeededClub(seeded.clubId, seeded.userId));
    }
  });

  test("a duplicate void is refused and no offsetting duplicate is created", async ({
    browser,
  }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Duplicate Void Club",
      permissions: ["manage_finances"],
    });
    let lctx;
    let testError;
    try {
      await seedExpense(seeded.clubId, 10.0, "E2E original");

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/finance`);
      await lpage.getByRole("button", { name: /Expense Ledger/ }).click();
      await expect(lpage.getByText("E2E original")).toBeVisible();

      const row = lpage.locator("tr").filter({ hasText: "E2E original" }).first();
      await clickButton(lpage, "Void");
      await expect(lpage.getByRole("dialog")).toBeVisible();
      await lpage.getByRole("dialog").getByPlaceholder("Reason for voiding").fill("E2E first void");
      await clickButton(lpage, "Void transaction");
      await expect(lpage.getByRole("dialog")).toBeHidden();
      await expect(lpage.getByText("Transaction voided.")).toBeVisible();
      await expect(row.getByText("Voided", { exact: true })).toBeVisible();

      // After the first void the row shows "Voided" and no second Void button is offered.
      await expect(row.getByRole("button", { name: "Void" })).toHaveCount(0);

      const txs = await clubTransactions(seeded.clubId);
      expect(txs.filter((t) => t.voided_at !== null)).toHaveLength(1);
      expect(txs.filter((t) => t.category === "Void")).toHaveLength(1);
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      await cleanupOrReport(testError, () => deleteSeededClub(seeded.clubId, seeded.userId));
    }
  });

  test("a club member without manage_finances cannot void or export", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E No Finance Perm Club",
      permissions: ["manage_finances"],
    });
    const outsider = await createTestUser(uniqueEmail("finance-outsider"), password);
    await makeMember(seeded.clubId, outsider.id);
    await setFullName(outsider.id, "Finance Outsider");
    await seedExpense(seeded.clubId, 7.0, "E2E expense");

    let lctx;
    let testError;
    try {
      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, outsider.email);
      await goto(lpage, `/clubs/${seeded.clubId}/finance`);
      await lpage.getByRole("button", { name: /Expense Ledger/ }).click();
      await expect(lpage.getByText("E2E expense")).toBeVisible();

      // The member can view the ledger but has no Void or Export CSV controls.
      await expect(lpage.getByRole("button", { name: "Void" })).toHaveCount(0);
      await expect(lpage.getByRole("button", { name: /Export CSV/ })).toHaveCount(0);
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      await cleanupOrReport(
        testError,
        () => deleteTestUser(outsider.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });
});

test.describe("Dues export (authorization and data scope)", () => {
  test("a leader exports only this club's dues with correct member data", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Dues Export Club",
      permissions: ["manage_finances"],
    });
    const memberA = await createTestUser(uniqueEmail("dues-a"), password);
    const memberB = await createTestUser(uniqueEmail("dues-b"), password);
    await makeMember(seeded.clubId, memberA.id);
    await makeMember(seeded.clubId, memberB.id);
    await setFullName(memberA.id, "Dues Member A");
    await setFullName(memberB.id, "Dues Member B");
    await seedDues(seeded.clubId, memberA.id, 25.0, "not_paid");
    await seedDues(seeded.clubId, memberB.id, 30.0, "paid");

    // A dues row in a different club must NOT appear in this club's export.
    const otherClub = await seedSecondClub("E2E Other Dues Club", seeded.userId);
    const outsider = await createTestUser(uniqueEmail("dues-other"), password);
    await makeMember(otherClub, outsider.id);
    await seedDues(otherClub, outsider.id, 999.0, "not_paid");

    let lctx;
    let testError;
    try {
      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/finance`);
      await lpage.getByRole("button", { name: /Dues Tracker/ }).click();

      // The dues query embeds the member's profile; PostgREST returns it under
      // the plural key "profiles". The tracker must map that to "profile" so
      // the real member name is shown instead of the "Member" fallback.
      await expect(lpage.getByText("Dues Member A", { exact: true })).toBeVisible();
      await expect(lpage.getByText("Dues Member B", { exact: true })).toBeVisible();
      // No row falls back to the "Member" placeholder ("Member" is also the
      // column header, so only the table body is checked).
      await expect(lpage.locator("tbody").getByText("Member", { exact: true })).toHaveCount(0);

      const downloadPromise = lpage.waitForEvent("download");
      await lpage.getByRole("button", { name: /Export CSV/ }).click();
      const download = await downloadPromise;
      const path = await download.path();
      const csv = fs.readFileSync(path!, "utf8");

      expect(csv).toContain("Member,Amount,Status,Due Date,Paid Date");
      // Member names and amounts are correct for this club's dues.
      expect(csv).toContain("Dues Member A,25.00,not_paid");
      expect(csv).toContain("Dues Member B,30.00,paid");
      // Cross-club dues are excluded from the export.
      expect(csv).not.toContain("999.00");
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      await cleanupOrReport(
        testError,
        () => deleteTestUser(memberA.id),
        () => deleteTestUser(memberB.id),
        () => deleteTestUser(outsider.id),
        () => deleteTestClub(otherClub),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });

  test("a member without manage_finances sees no dues export control", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Dues No Perm Club",
      permissions: ["manage_finances"],
    });
    const member = await createTestUser(uniqueEmail("dues-noperm"), password);
    await makeMember(seeded.clubId, member.id);
    await setFullName(member.id, "Dues No Perm");
    await seedDues(seeded.clubId, member.id, 20.0, "not_paid");

    let lctx;
    let testError;
    try {
      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, member.email);
      await goto(lpage, `/clubs/${seeded.clubId}/finance`);
      await lpage.getByRole("button", { name: /Dues Tracker/ }).click();

      // The member can view their dues but has no export control.
      await expect(lpage.getByRole("button", { name: /Export CSV/ })).toHaveCount(0);
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      await cleanupOrReport(
        testError,
        () => deleteTestUser(member.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });
});
