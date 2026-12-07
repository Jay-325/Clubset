import { test, expect } from "@playwright/test";
import {
  cleanupOrReport,
  createClub,
  createTestUser,
  deleteSeededClub,
  deleteTestClub,
  deleteTestUser,
  goto,
  login,
  seedClubWithLeader,
  uniqueEmail,
} from "./helpers";

test.describe("Clubs and membership", () => {
  const password = "E2eTest#9876!";

  test("student creates a club and three distinct students verify it", async ({ browser }) => {
    const createdUsers: string[] = [];
    let clubId: string | undefined;
    let testError;
    try {
      // --- Student 1: create user, log in, create a club ---
      const ctx1 = await browser.newContext();
      const page1 = await ctx1.newPage();
      const email1 = uniqueEmail("s1");
      const user1 = await createTestUser(email1, password);
      createdUsers.push(user1.id);
      await login(page1, email1, password);
      clubId = await createClub(page1, "E2E Robotics Club");
      const clubUrl = `/clubs/${clubId}/`;

      // The founder is the first of the three confirmations.
      await expect(page1.getByText(/of 3 students/)).toBeVisible();
      await ctx1.close();

      // --- Student 2: create user, log in, verify the club ---
      const ctx2 = await browser.newContext();
      const page2 = await ctx2.newPage();
      const email2 = uniqueEmail("s2");
      const user2 = await createTestUser(email2, password);
      createdUsers.push(user2.id);
      await login(page2, email2, password);
      await goto(page2, clubUrl);
      await page2.getByRole("button", { name: "Confirm this club" }).click();
      await expect(page2.getByText(/2 of 3 students/)).toBeVisible();
      await ctx2.close();

      // --- Student 3: create user, log in, verify the club ---
      const ctx3 = await browser.newContext();
      const page3 = await ctx3.newPage();
      const email3 = uniqueEmail("s3");
      const user3 = await createTestUser(email3, password);
      createdUsers.push(user3.id);
      await login(page3, email3, password);
      await goto(page3, clubUrl);
      await page3.getByRole("button", { name: "Confirm this club" }).click();
      await expect(page3.getByText(/All three students have confirmed/)).toBeVisible();
      await ctx3.close();
    } catch (err) {
      testError = err;
    } finally {
      // Clean up the club (cascades the three verification rows) and every
      // student user (each cascades to its profile). Safe to repeat. Every
      // deletion is attempted even if an earlier one fails; the original test
      // failure is preserved while cleanup failures are reported separately.
      await cleanupOrReport(
        testError,
        ...createdUsers.map((userId) => () => deleteTestUser(userId)),
        () => (clubId ? deleteTestClub(clubId) : undefined),
      );
    }
  });

  test("a non-member only sees the public welcome page", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Private Club",
      permissions: [],
    });
    const ctx = await browser.newContext();
    const page = await ctx.newPage();
    let outsiderId: string | undefined;
    let testError;
    try {
      const email = uniqueEmail("outsider");
      const user = await createTestUser(email, password);
      outsiderId = user.id;
      await login(page, email, password);
      await goto(page, `/clubs/${seeded.clubId}/`);

      // Discovery is allowed, membership is not: the public welcome page renders
      // and none of the members-only club navigation is exposed.
      await expect(page.getByRole("button", { name: "Apply to join" })).toBeVisible();
      await expect(page.getByText("Your club")).toHaveCount(0);
      await expect(page.getByText("No announcements yet.")).toHaveCount(0);
    } catch (err) {
      testError = err;
    } finally {
      await ctx.close();
      // Attempt every cleanup even if an earlier operation fails; preserve the
      // original test failure while reporting cleanup failures separately.
      await cleanupOrReport(
        testError,
        () => (outsiderId ? deleteTestUser(outsiderId) : undefined),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });
});
