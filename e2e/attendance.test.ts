import { test, expect } from "@playwright/test";
import {
  cleanupOrReport,
  createTestUser,
  deleteSeededClub,
  deleteTestUser,
  goto,
  login,
  seedClubWithLeader,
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

async function seedEvent(clubId: string, title: string) {
  const start = new Date(Date.now() + 86_400_000);
  const { data, error } = await serviceSupabase
    .from("events")
    .insert({
      club_id: clubId,
      title,
      starts_at: start.toISOString(),
      ends_at: new Date(start.getTime() + 3_600_000).toISOString(),
      rsvp_enabled: true,
    })
    .select("id")
    .single();
  if (error) throw error;
  return data.id;
}

async function rsvpGoing(eventId: string, userId: string) {
  const { error } = await serviceSupabase.from("rsvps").insert({
    event_id: eventId,
    user_id: userId,
    status: "going",
  });
  if (error) throw error;
}

/** Read the attendance.status for one student/event straight from the DB. */
async function attendanceStatus(eventId: string, userId: string) {
  const { data, error } = await serviceSupabase
    .from("attendance")
    .select("status")
    .eq("event_id", eventId)
    .eq("user_id", userId)
    .single();
  if (error) throw error;
  return data.status;
}

test.describe("Attendance roster (PGRST201 fix)", () => {
  test("a leader sees RSVP records instead of 'Nobody has RSVPed'", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Attendance Roster Club",
      permissions: ["manage_attendance", "manage_events"],
    });

    let student;
    let eventId;
    let lctx;
    let testError;
    try {
      student = await createTestUser(uniqueEmail("roster-student"), password);
      await makeMember(seeded.clubId, student.id);
      // Give the student a display name so the roster can show it.
      await serviceSupabase
        .from("profiles")
        .update({ full_name: "Roster Test Student" })
        .eq("id", student.id);

      eventId = await seedEvent(seeded.clubId, "E2E Weekly Meeting");
      await rsvpGoing(eventId, student.id);

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/attendance`);
      await lpage
        .getByRole("button", { name: /E2E Weekly Meeting/ })
        .first()
        .click();
      // Let the attendance query (and its profiles embed) settle as the leader.
      await lpage.waitForLoadState("networkidle");

      // Roster query must not throw PGRST201; the RSVP record must appear.
      await expect(lpage.getByText("Nobody has RSVPed for this event yet.")).toBeHidden();
      await expect(lpage.getByText("Roster Test Student")).toBeVisible();
      await expect(
        lpage.locator("li").filter({ hasText: "Roster Test Student" }).getByText("from RSVP"),
      ).toBeVisible();
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      // Attempt every deletion even if an earlier cleanup operation fails.
      await cleanupOrReport(
        testError,
        () => deleteTestUser(student?.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });

  test("a leader can veto an RSVP through the roster UI", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Attendance Veto Club",
      permissions: ["manage_attendance", "manage_events"],
    });

    let student;
    let eventId;
    let lctx;
    let testError;
    try {
      student = await createTestUser(uniqueEmail("veto-student"), password);
      await makeMember(seeded.clubId, student.id);
      await serviceSupabase
        .from("profiles")
        .update({ full_name: "Veto Test Student" })
        .eq("id", student.id);

      eventId = await seedEvent(seeded.clubId, "E2E Weekly Meeting");
      await rsvpGoing(eventId, student.id);

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/attendance`);
      await lpage
        .getByRole("button", { name: /E2E Weekly Meeting/ })
        .first()
        .click();
      await lpage.waitForLoadState("networkidle");

      await expect(lpage.getByText("Veto Test Student")).toBeVisible();
      await lpage
        .getByRole("button", { name: /Veto RSVP/ })
        .first()
        .click();
      // Wait for the veto dialog to mount before confirming. Two buttons share
      // the name "Veto RSVP" (roster button opens the dialog; dialog confirm
      // button performs the veto), so scope the second click to the dialog.
      await expect(lpage.getByRole("dialog")).toBeVisible();
      await lpage
        .getByRole("dialog")
        .getByRole("button", { name: /Veto RSVP/ })
        .click();
      // The dialog only closes after veto_rsvp()/correct_attendance() resolves,
      // so waiting here ensures the RPC completes before the context closes.
      await expect(lpage.getByRole("dialog")).toBeHidden();
      // Veto records did_not_attend via correct_attendance; RSVP intent stays
      // distinct. Assert before deletion; the assertion runs in `try` so a
      // failure still runs `finally` cleanup and never masks it.
      expect(await attendanceStatus(eventId, student.id)).toBe("did_not_attend");
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      // Attempt every deletion even if an earlier cleanup operation fails.
      await cleanupOrReport(
        testError,
        () => deleteTestUser(student?.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });

  test("a leader can add manual attendance through the roster UI", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Attendance Manual Club",
      permissions: ["manage_attendance", "manage_events"],
    });

    let student;
    let eventId;
    let studentName;
    let lctx;
    let testError;
    try {
      student = await createTestUser(uniqueEmail("manual-student"), password);
      await makeMember(seeded.clubId, student.id);
      // Unique name per run prevents matching stale profiles from prior runs.
      studentName = `Manual Test Student ${Date.now()}`;
      await serviceSupabase
        .from("profiles")
        .update({ full_name: studentName })
        .eq("id", student.id);

      eventId = await seedEvent(seeded.clubId, "E2E Weekly Meeting");

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/attendance`);
      await lpage
        .getByRole("button", { name: /E2E Weekly Meeting/ })
        .first()
        .click();
      await lpage.waitForLoadState("networkidle");

      // No RSVP record exists yet, so the roster is empty.
      await expect(lpage.getByText("Nobody has RSVPed for this event yet.")).toBeVisible();

      // Manual add: search for the student by unique name and add them.
      await lpage.getByPlaceholder("Search a student").fill(studentName);
      await lpage.getByRole("button", { name: studentName }).click();

      // The manually added student now appears on the roster as attended.
      await expect(lpage.getByText(studentName)).toBeVisible();
      await expect(lpage.getByText("added by a leader")).toBeVisible();
      // Assert before deletion; runs in `try` so a failure still runs `finally`
      // cleanup and never masks it.
      expect(await attendanceStatus(eventId, student.id)).toBe("attended");
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      // Attempt every deletion even if an earlier cleanup operation fails.
      await cleanupOrReport(
        testError,
        () => deleteTestUser(student?.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });

  test("a non-leader member sees the read-only attendance experience", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Attendance Member Club",
      permissions: ["manage_events"], // no manage_attendance
    });

    let lctx;
    let testError;
    try {
      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/attendance`);

      await expect(lpage.getByText("My attendance")).toBeVisible();
      await expect(
        lpage.getByRole("button", { name: /Confirm and finalize attendance/ }),
      ).toHaveCount(0);
      await expect(lpage.getByRole("button", { name: /Veto RSVP/ })).toHaveCount(0);
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      // Clean up the club + leader. Best-effort; never masks the test failure.
      await cleanupOrReport(testError, () => deleteSeededClub(seeded.clubId, seeded.userId));
    }
  });
});

test.describe("Attendance finalization", () => {
  test("finalizing without veto leaves an unconfirmed RSVP as pending", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Attendance Defect Club",
      permissions: ["manage_attendance", "manage_events"],
    });

    let student;
    let eventId;
    let lctx;
    let testError;
    try {
      student = await createTestUser(uniqueEmail("defect-student"), password);
      await makeMember(seeded.clubId, student.id);
      eventId = await seedEvent(seeded.clubId, "E2E Weekly Meeting");
      await rsvpGoing(eventId, student.id);

      // Before finalization: the RSVP is an unconfirmed expectation, not attendance.
      expect(await attendanceStatus(eventId, student.id)).toBe("rsvp_pending");

      // --- Leader opens attendance and finalizes WITHOUT vetoing the no-show ---
      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/attendance`);
      await lpage
        .getByRole("button", { name: /E2E Weekly Meeting/ })
        .first()
        .click();
      await lpage.getByRole("button", { name: /Confirm and finalize attendance/ }).click();
      await expect(lpage.getByText("Finalized", { exact: true })).toBeVisible();
      // FIXED: the student who never showed up keeps rsvp_pending, not attended
      // credit. Assert before deletion; runs in `try` so a failure still runs
      // `finally` cleanup and never masks it.
      expect(await attendanceStatus(eventId, student.id)).toBe("rsvp_pending");
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      // Attempt every deletion even if an earlier cleanup operation fails.
      await cleanupOrReport(
        testError,
        () => deleteTestUser(student?.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });

  test("a member without manage_attendance cannot finalize attendance", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Attendance No-Perm Club",
      permissions: [],
    });

    let lctx;
    let testError;
    try {
      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/attendance`);

      await expect(lpage.getByText("My attendance")).toBeVisible();
      await expect(
        lpage.getByRole("button", { name: /Confirm and finalize attendance/ }),
      ).toHaveCount(0);
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      // Clean up the club + leader. Best-effort; never masks the test failure.
      await cleanupOrReport(testError, () => deleteSeededClub(seeded.clubId, seeded.userId));
    }
  });
});
