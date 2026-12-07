import { test, expect } from "@playwright/test";
import {
  cleanupOrReport,
  createTestUser,
  deleteSeededClub,
  deleteTestUser,
  goto,
  login,
  seedClubWithLeader,
  seedEvent,
  uniqueEmail,
} from "./helpers";

const password = "E2eTest#9876!";

/** `datetime-local` value in the browser's local time zone. */
function localDateTimeInput(date: Date) {
  const pad = (value: number) => String(value).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

test.describe("Events and attendance", () => {
  test("a leader creates an event and it appears under Upcoming", async ({ browser }) => {
    let seeded;
    let ctx;
    let testError;
    try {
      seeded = await seedClubWithLeader({
        name: "E2E Event Club",
        permissions: ["manage_events"],
      });
      ctx = await browser.newContext();
      const page = await ctx.newPage();

      await login(page, seeded.email);
      await goto(page, `/clubs/${seeded.clubId}/events`);
      await expect(page.getByRole("heading", { name: /events/i })).toBeVisible();

      const startsAt = new Date(Date.now() + 86_400_000);
      const endsAt = new Date(startsAt.getTime() + 3_600_000);
      await page.fill('input[id="event-title"]', "E2E Weekly Meeting");
      await page.fill('input[id="event-starts"]', localDateTimeInput(startsAt));
      await page.fill('input[id="event-ends"]', localDateTimeInput(endsAt));
      await page.click('button:has-text("Create Event")');

      // The created event is rendered from the server, not from local state.
      await expect(page.getByText("E2E Weekly Meeting")).toBeVisible();
      await expect(page.getByText("Nothing scheduled yet")).toHaveCount(0);
    } catch (err) {
      testError = err;
    } finally {
      if (ctx) await ctx.close();
      // Attempt every cleanup even if an earlier operation fails; preserve the
      // original test failure while reporting cleanup failures separately.
      await cleanupOrReport(testError, () =>
        seeded ? deleteSeededClub(seeded.clubId, seeded.userId) : undefined,
      );
    }
  });

  test("non-member cannot see another club's events", async ({ browser }) => {
    let seeded;
    let ctx;
    let outsiderId;
    let testError;
    try {
      seeded = await seedClubWithLeader({
        name: "E2E Other Club",
        permissions: [],
      });
      await seedEvent(seeded.clubId, "E2E Private Strategy Meeting");

      ctx = await browser.newContext();
      const page = await ctx.newPage();
      const email = uniqueEmail("outsider");
      const user = await createTestUser(email, password);
      outsiderId = user.id;
      await login(page, email, password);
      await goto(page, `/clubs/${seeded.clubId}/events`);

      // RLS denies the event rows, so the private title is never rendered.
      await expect(page.getByText("E2E Private Strategy Meeting")).toHaveCount(0);
      await expect(page.getByText("Nothing scheduled yet")).toBeVisible();
    } catch (err) {
      testError = err;
    } finally {
      if (ctx) await ctx.close();
      // Attempt every cleanup even if an earlier operation fails; preserve the
      // original test failure while reporting cleanup failures separately.
      await cleanupOrReport(
        testError,
        () => (outsiderId ? deleteTestUser(outsiderId) : undefined),
        () => (seeded ? deleteSeededClub(seeded.clubId, seeded.userId) : undefined),
      );
    }
  });
});
