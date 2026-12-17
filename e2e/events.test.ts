import { test, expect } from "@playwright/test";
import { createClient } from "@supabase/supabase-js";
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

  test("a member can RSVP going and then switch to not going", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E RSVP Club",
      permissions: ["manage_events"],
    });
    const member = await createTestUser(uniqueEmail("rsvp-member"), password);
    let lctx;
    let testError;
    try {
      await makeMember(seeded.clubId, member.id);
      await seedEvent(seeded.clubId, "E2E RSVP Event");

      // Ensure the seeded event has RSVP enabled and capture its id.
      await serviceSupabase
        .from("events")
        .update({ rsvp_enabled: true })
        .eq("club_id", seeded.clubId);
      const { data: events, error: eventsError } = await serviceSupabase
        .from("events")
        .select("id")
        .eq("club_id", seeded.clubId)
        .order("created_at", { ascending: false })
        .limit(1);
      if (eventsError) throw eventsError;
      const eventId = events![0].id;

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, member.email);
      await goto(lpage, "/calendar");

      // The seeded event appears on the calendar and offers RSVP buttons.
      await expect(lpage.getByText("E2E RSVP Event")).toBeVisible();
      await expect(lpage.getByRole("button", { name: "Going", exact: true })).toBeVisible();
      await lpage.getByRole("button", { name: "Going", exact: true }).click();
      await expect(lpage.getByText(/RSVP'd going/i)).toBeVisible();

      const { data: afterGoing } = await serviceSupabase
        .from("rsvps")
        .select("status")
        .eq("event_id", eventId)
        .eq("user_id", member.id)
        .single();
      expect(afterGoing!.status).toBe("going");

      // Switch to not going.
      await lpage.getByRole("button", { name: "Not going", exact: true }).click();
      await expect(lpage.getByText(/RSVP'd not going/i)).toBeVisible();

      const { data: afterNotGoing } = await serviceSupabase
        .from("rsvps")
        .select("status")
        .eq("event_id", eventId)
        .eq("user_id", member.id)
        .single();
      expect(afterNotGoing!.status).toBe("not_going");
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
