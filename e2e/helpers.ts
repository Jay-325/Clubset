import { expect, type Page } from "@playwright/test";
import { createClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

// Load .env so service-role credentials are available in the test process.
for (const line of readFileSync(new URL("../.env", import.meta.url), "utf8").split("\n")) {
  const [key, ...rest] = line.split("=");
  if (key && rest.length && !process.env[key]) {
    process.env[key] = rest.join("=");
  }
}

const serviceSupabase = createClient(
  process.env["VITE_SUPABASE_URL"]!,
  process.env["SUPABASE_SERVICE_ROLE_KEY"]!,
);

export const PASSWORD = "E2eTest#9876!";

/** Unique email suffix so repeated runs don't collide. */
export const uniqueEmail = (prefix: string) =>
  `${prefix}+${Date.now()}-${Math.random().toString(36).slice(2, 7)}@clubset.test`;

/**
 * Wait until React has hydrated the current page.
 *
 * The dev server serves server-rendered HTML before the client bundle runs, and
 * a click on a not-yet-hydrated form performs a native GET submit (e.g.
 * `/login?`) instead of calling the app's handler. React attaches
 * `__reactProps$<id>` to host elements when it hydrates, so that is the signal.
 */
export async function waitForHydration(page: Page) {
  await page.waitForFunction(
    () => {
      const el = document.querySelector("input, button, [role=tab]");
      return !!el && Object.keys(el).some((k) => k.startsWith("__reactProps$"));
    },
    undefined,
    { timeout: 30_000 },
  );
}

/** Navigate and wait for hydration before interacting. */
export async function goto(page: Page, path: string) {
  await page.goto(path);
  await waitForHydration(page);
}

/** Create a confirmed user via the Supabase Admin API (service role). */
export async function createTestUser(email: string, password = PASSWORD) {
  const { data, error } = await serviceSupabase.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
  });
  if (error) throw error;
  return data!.user;
}

/** Wait for the SPA to settle on a path (client-side navigation fires no load event). */
export async function waitForPath(page: Page, pattern: RegExp) {
  await expect.poll(() => new URL(page.url()).pathname, { timeout: 30_000 }).toMatch(pattern);
}

/**
 * New accounts start with an incomplete profile and are redirected to
 * /onboarding, which gates every other authenticated route.
 */
export async function completeOnboarding(page: Page) {
  if (!new URL(page.url()).pathname.startsWith("/onboarding")) return;
  await waitForHydration(page);
  await page.fill('input[id="name"]', "E2E Student");
  await page.click('button[type="submit"]:has-text("Finish setup")');
  await waitForPath(page, /^\/$/);
}

/** Log in a student via email + password, finishing onboarding if required. */
export async function login(page: Page, email: string, password = PASSWORD) {
  await goto(page, "/login");
  await page.fill('input[id="student-email"]', email);
  await page.fill('input[id="student-password"]', password);
  await page.click('button[type="submit"]:has-text("Continue")');
  await waitForPath(page, /^\/(onboarding)?$/);
  await completeOnboarding(page);
}

/** Log out via the AppShell sign-out button (desktop and mobile both render one). */
export async function logout(page: Page) {
  await page.locator('[aria-label="Sign out"]').first().click();
  await waitForPath(page, /^\/login$/);
}

/** Assert the user is redirected to login when accessing a protected route. */
export async function expectProtectedRedirect(page: Page, url: string) {
  await page.goto(url);
  await expect(page).toHaveURL(/\/login$/);
}

/**
 * Create a club through the UI and return its id.
 *
 * /clubs/new renders the verification step inline; it does not navigate to the
 * club page, so the id comes from the "Open the club page to share" link.
 */
export async function createClub(page: Page, name: string) {
  await goto(page, "/clubs/new");
  await page.fill('input[id="club-name"]', name);
  await page.fill('textarea[id="club-description"]', "E2E test club");
  // The radio inputs carry no value attribute, so pick the first type.
  await page.getByRole("radio").first().check();
  await page.click('button:has-text("Create club and get verification code")');

  const link = page.getByRole("link", { name: "Open the club page to share" });
  await expect(link).toBeVisible();
  const href = await link.getAttribute("href");
  const match = href?.match(/\/clubs\/([0-9a-f-]{36})/);
  if (!match) throw new Error(`Unexpected club link: ${href}`);
  return match[1];
}

/**
 * Seed an approved club with one active leader holding `permissions`.
 *
 * A club founder has no membership, so the club page renders the public welcome
 * page and none of the management routes are reachable. Tests for Events and
 * Finance need a real member with the matching permission.
 */
export async function seedClubWithLeader({
  name,
  permissions,
}: {
  name: string;
  permissions: string[];
}) {
  const email = uniqueEmail("leader");
  const user = await createTestUser(email);
  let clubId: string | undefined;

  try {
    // Seeded leaders are treated as having completed onboarding so they land on
    // the club page instead of the onboarding gate.
    await serviceSupabase.from("profiles").update({ onboarding_complete: true }).eq("id", user.id);

    const { data: school, error: schoolError } = await serviceSupabase
      .from("schools")
      .select("id")
      .limit(1)
      .single();
    if (schoolError) throw schoolError;

    const { data: club, error: clubError } = await serviceSupabase
      .from("clubs")
      .insert({
        school_id: school!.id,
        name,
        description: "Seeded club for E2E",
        type: "recreational",
        status: "approved",
        founder_id: user.id,
      })
      .select("id")
      .single();
    if (clubError) throw clubError;
    clubId = club!.id;

    const { error: membershipError } = await serviceSupabase.from("memberships").insert({
      club_id: club!.id,
      user_id: user.id,
      status: "active",
      joined_at: new Date().toISOString(),
    });
    if (membershipError) throw membershipError;

    const { data: role, error: roleError } = await serviceSupabase
      .from("leadership_roles")
      .insert({ club_id: club!.id, name: "E2E Leader", permissions })
      .select("id")
      .single();
    if (roleError) throw roleError;

    const { error: assignmentError } = await serviceSupabase
      .from("role_assignments")
      .insert({ role_id: role!.id, club_id: club!.id, user_id: user.id });
    if (assignmentError) throw assignmentError;

    return { clubId: club!.id, email, userId: user.id };
  } catch (error) {
    // Seed failed midway: remove whatever was created so far so no test data
    // leaks, then re-throw so the test still fails on the real problem.
    if (clubId) {
      const { error: clubError } = await serviceSupabase.from("clubs").delete().eq("id", clubId);
      if (clubError && !isMissingRecord(clubError)) {
        // Best-effort: surface but don't mask the original seed failure.
        console.error("Partial-seed club cleanup failed:", clubError.message);
      }
    }
    const { error: userError } = await serviceSupabase.auth.admin.deleteUser(user.id);
    if (userError && !isMissingRecord(userError)) {
      console.error("Partial-seed user cleanup failed:", userError.message);
    }
    throw error;
  }
}

/** Seed one upcoming event so isolation tests have private data to look for. */
export async function seedEvent(clubId: string, title: string) {
  const start = new Date(Date.now() + 86_400_000);
  const { error } = await serviceSupabase.from("events").insert({
    club_id: clubId,
    title,
    starts_at: start.toISOString(),
    ends_at: new Date(start.getTime() + 3_600_000).toISOString(),
  });
  if (error) throw error;
}

/** Seed one expense so isolation and summary tests have data to look for. */
export async function seedExpense(clubId: string, amount: number, description: string) {
  const { error } = await serviceSupabase.from("transactions").insert({
    club_id: clubId,
    type: "expense",
    amount,
    category: "Supplies",
    description,
  });
  if (error) throw error;
}

/** Remove a seeded club and its leader. Cascades cover memberships, roles,
 * events, RSVPs, attendance and transactions; deleting the leader user then
 * cascades to the profile and any remaining profile-linked rows (dues, ...).
 * Safe to call more than once. */
export async function deleteSeededClub(clubId: string, userId: string) {
  await deleteTestClub(clubId);
  await deleteTestUser(userId);
}

/** A deletion that found nothing to remove is not an error; anything else is.
 *
 * Only message-based missing-record signals are recognized. A bare 4xx code is
 * deliberately NOT treated as missing: 4xx can mean permission, validation or
 * constraint failures, which must surface. Database deletes matching zero rows
 * normally return `error: null`, so they already count as success here. */
function isMissingRecord(error: { message?: string; code?: string } | null): boolean {
  if (!error) return false;
  const msg = String(error.message ?? "").toLowerCase();
  return msg.includes("not found") || msg.includes("does not exist") || msg.includes("no rows");
}

/** Delete a test-created club and everything owned by it. Safe to repeat.
 *
 * Supabase deletion calls return `{ error }`; they do not necessarily throw.
 * Only a genuinely already-deleted/missing record counts as success. */
export async function deleteTestClub(clubId: string) {
  const { error } = await serviceSupabase.from("clubs").delete().eq("id", clubId);
  if (error && !isMissingRecord(error)) throw error;
}

/** Delete a test-created auth user through the service client. Cascades to the
 * profile and all profile-referenced rows. Safe to repeat.
 *
 * Supabase deletion calls return `{ error }`; they do not necessarily throw.
 * Only a genuinely already-deleted/missing record counts as success. */
export async function deleteTestUser(userId: string) {
  const { error } = await serviceSupabase.auth.admin.deleteUser(userId);
  if (error && !isMissingRecord(error)) throw error;
}

/** Run every cleanup operation, even if an earlier one fails, collecting
 * failures. Preserve the caller's test/setup error when one exists; surface
 * cleanup failures when the test otherwise passes; when both fail, preserve the
 * original failure while reporting cleanup failures alongside it. */
export async function cleanupOrReport(
  testError: unknown | undefined,
  ...ops: Array<() => Promise<unknown>>
): Promise<void> {
  const cleanupErrors: Error[] = [];
  for (const op of ops) {
    try {
      await op();
    } catch (err) {
      cleanupErrors.push(err instanceof Error ? err : new Error(String(err)));
    }
  }
  if (cleanupErrors.length === 0) {
    if (testError) throw testError;
    return;
  }
  const cleanupMsg = cleanupErrors.map((e) => e.message).join("; ");
  if (testError) {
    throw new Error(`${String(testError)} [cleanup also failed: ${cleanupMsg}]`, {
      cause: testError,
    });
  }
  throw new Error(`Cleanup failed: ${cleanupMsg}`);
}
