import { test, expect } from "@playwright/test";
import {
  createTestUser,
  deleteSeededClub,
  goto,
  login,
  seedClubWithLeader,
  seedExpense,
  uniqueEmail,
} from "./helpers";

const password = "E2eTest#9876!";

test.describe("Finances", () => {
  test("a leader records an expense and the summary reflects it", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Finance Club",
      permissions: ["manage_finances"],
    });
    const ctx = await browser.newContext();
    const page = await ctx.newPage();

    try {
      await login(page, seeded.email);
      await goto(page, `/clubs/${seeded.clubId}/finance`);
      await expect(page.getByRole("heading", { name: "Finance" })).toBeVisible();

      await page.getByRole("button", { name: /Expense Ledger/ }).click();
      await page.getByPlaceholder("0.00").fill("42.50");
      await page.getByPlaceholder("What was it for?").fill("E2E supplies");
      await page.getByRole("button", { name: "Add", exact: true }).click();

      // The ledger row comes from the database.
      await expect(page.getByText("E2E supplies")).toBeVisible();
      await expect(page.getByText("No expenses recorded yet.")).toHaveCount(0);
      // The summary is read from the club_finances view. If the view is not
      // readable by `authenticated`, this stays $0.00.
      await expect(page.getByText("$42.50", { exact: true }).first()).toBeVisible();
    } finally {
      await ctx.close();
      await deleteSeededClub(seeded.clubId, seeded.userId);
    }
  });

  test("non-member cannot see another club's finances", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Secret Finances",
      permissions: [],
    });
    await seedExpense(seeded.clubId, 99.99, "E2E private expense");

    const ctx = await browser.newContext();
    const page = await ctx.newPage();

    try {
      const email = uniqueEmail("outsider3");
      await createTestUser(email, password);
      await login(page, email, password);
      await goto(page, `/clubs/${seeded.clubId}/finance`);

      await page.getByRole("button", { name: /Expense Ledger/ }).click();

      // RLS denies the transaction rows, so the private expense never renders.
      await expect(page.getByText("E2E private expense")).toHaveCount(0);
      await expect(page.getByText("No expenses recorded yet.")).toBeVisible();
    } finally {
      await ctx.close();
      await deleteSeededClub(seeded.clubId, seeded.userId);
    }
  });
});
