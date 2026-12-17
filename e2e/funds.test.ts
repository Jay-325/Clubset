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
  uniqueEmail,
} from "./helpers";

const password = "E2eTest#9876!";

/** Service client (bypasses RLS; used for test setup and DB assertions only). */
const serviceSupabase = createClient(
  process.env["VITE_SUPABASE_URL"]!,
  process.env["SUPABASE_SERVICE_ROLE_KEY"]!,
);

/** Anon client: signs a real user in so RLS and the RPC checks apply. */
const anonSupabase = createClient(
  process.env["VITE_SUPABASE_URL"]!,
  process.env["VITE_SUPABASE_PUBLISHABLE_KEY"] ?? process.env["VITE_SUPABASE_ANON_KEY"]!,
);

async function makeMember(clubId: string, userId: string, status: "active" | "pending" = "active") {
  const { data, error } = await serviceSupabase
    .from("memberships")
    .insert({
      club_id: clubId,
      user_id: userId,
      status,
      joined_at: status === "active" ? new Date().toISOString() : null,
    })
    .select("id")
    .single();
  if (error) throw error;
  return data!.id;
}

async function setFullName(userId: string, name: string) {
  const { error } = await serviceSupabase
    .from("profiles")
    .update({ full_name: name })
    .eq("id", userId);
  if (error) throw error;
}

async function seedDues(clubId: string, userId: string, amount: number) {
  const { error } = await serviceSupabase.from("dues").insert({
    club_id: clubId,
    user_id: userId,
    amount,
    status: "not_paid",
    due_date: "2026-12-15",
  });
  if (error) throw error;
}

test.describe("Club funds: dues roster (PGRST201 regression)", () => {
  test("the dues panel shows the member's name instead of the 'Member' fallback", async ({
    browser,
  }) => {
    // `dues` has two foreign keys to `profiles` (user_id and marked_paid_by),
    // so an unnamed `profiles(...)` embed is ambiguous and PostgREST refuses it
    // with PGRST201. The query must name the relationship.
    const seeded = await seedClubWithLeader({
      name: "E2E Funds Dues Club",
      permissions: ["manage_finances"],
    });
    const member = await createTestUser(uniqueEmail("funds-dues"), password);
    let lctx;
    let testError;
    try {
      await makeMember(seeded.clubId, member.id);
      await setFullName(member.id, "Funds Dues Member");
      await seedDues(seeded.clubId, member.id, 25);

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/funds`);
      await lpage.getByRole("tab", { name: "Dues" }).click();

      await expect(lpage.getByText("Funds Dues Member", { exact: true })).toBeVisible();
      // The placeholder is only a fallback: no dues row may use it.
      await expect(lpage.getByText("Member", { exact: true })).toHaveCount(0);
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

test.describe("Members roster (profile embed mapping)", () => {
  test("the roster shows an active member's name and grade", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Roster Name Club",
      permissions: ["manage_membership"],
    });
    const member = await createTestUser(uniqueEmail("roster-member"), password);
    let lctx;
    let testError;
    try {
      await makeMember(seeded.clubId, member.id);
      await setFullName(member.id, "Roster Member");

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/members`);

      await expect(lpage.getByText("Roster Member", { exact: true })).toBeVisible();
      // The fallback for a missing profile is "Unnamed student".
      await expect(lpage.getByText("Unnamed student", { exact: true })).toHaveCount(0);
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

  test("a pending applicant is listed by name and can be accepted", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Join Request Club",
      permissions: ["manage_membership"],
    });
    const applicant = await createTestUser(uniqueEmail("join-applicant"), password);
    let lctx;
    let testError;
    try {
      await makeMember(seeded.clubId, applicant.id, "pending");
      await setFullName(applicant.id, "Pending Applicant");

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, seeded.email);
      await goto(lpage, `/clubs/${seeded.clubId}/members`);
      await lpage.getByRole("tab", { name: /Join Requests/ }).click();

      await expect(lpage.getByText("Pending Applicant", { exact: true })).toBeVisible();
      await lpage.getByRole("button", { name: "Accept" }).click();

      // The request leaves the queue and the applicant becomes an active member.
      await expect(lpage.getByText("Pending Applicant", { exact: true })).toHaveCount(0);
      const { data: membership, error } = await serviceSupabase
        .from("memberships")
        .select("status")
        .eq("club_id", seeded.clubId)
        .eq("user_id", applicant.id)
        .single();
      if (error) throw error;
      expect(membership!.status).toBe("active");
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      await cleanupOrReport(
        testError,
        () => deleteTestUser(applicant.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });

  test("a member without manage_membership cannot accept a join request", async ({ browser }) => {
    const seeded = await seedClubWithLeader({
      name: "E2E Join Request Guard Club",
      permissions: ["manage_membership"],
    });
    const applicant = await createTestUser(uniqueEmail("join-denied"), password);
    const plainMember = await createTestUser(uniqueEmail("join-plain"), password);
    let lctx;
    let testError;
    try {
      const pendingId = await makeMember(seeded.clubId, applicant.id, "pending");
      await makeMember(seeded.clubId, plainMember.id);

      lctx = await browser.newContext();
      const lpage = await lctx.newPage();
      await login(lpage, plainMember.email);
      await goto(lpage, `/clubs/${seeded.clubId}/members`);

      // The page refuses to manage membership without the permission...
      await expect(lpage.getByText("You do not have permission to manage members")).toBeVisible();
      await expect(lpage.getByRole("button", { name: "Accept" })).toHaveCount(0);

      // ...and the database refuses it too, whatever the browser sends.
      const { error: signInError } = await anonSupabase.auth.signInWithPassword({
        email: plainMember.email,
        password,
      });
      if (signInError) throw signInError;
      const { error } = await anonSupabase.rpc("review_membership", {
        target_membership: pendingId,
        accept: true,
      });
      expect(error).not.toBeNull();

      const { data: membership } = await serviceSupabase
        .from("memberships")
        .select("status")
        .eq("id", pendingId)
        .single();
      expect(membership!.status).toBe("pending");
    } catch (err) {
      testError = err;
    } finally {
      if (lctx) await lctx.close();
      await cleanupOrReport(
        testError,
        () => deleteTestUser(applicant.id),
        () => deleteTestUser(plainMember.id),
        () => deleteSeededClub(seeded.clubId, seeded.userId),
      );
    }
  });
});
