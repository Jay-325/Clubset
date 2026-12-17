import { test, expect, type Page } from "@playwright/test";
import { execFileSync } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createClient } from "@supabase/supabase-js";

import { cleanupOrReport, createTestUser, deleteTestUser, goto, uniqueEmail } from "./helpers";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

/** Admin client: creates recovery links and inspects auth state. */
const serviceSupabase = createClient(
  process.env["VITE_SUPABASE_URL"]!,
  process.env["SUPABASE_SERVICE_ROLE_KEY"]!,
);

/** Anon client: checks which password actually signs in. */
const anonSupabase = createClient(
  process.env["VITE_SUPABASE_URL"]!,
  process.env["VITE_SUPABASE_PUBLISHABLE_KEY"] ?? process.env["VITE_SUPABASE_ANON_KEY"]!,
);

const OLD_PASSWORD = "E2eOld#1234!";
const NEW_PASSWORD = "E2eNew#5678!";

/**
 * Create a recovery token in the shape the app's reset page consumes.
 *
 * `/reset-password` reads `?token_hash=` and calls
 * `verifyOtp({ token_hash, type: "recovery" })`. `admin.generateLink` is the
 * local source of that token shape: it returns `properties.hashed_token`.
 */
async function recoveryTokenHash(email: string) {
  const { data, error } = await serviceSupabase.auth.admin.generateLink({
    type: "recovery",
    email,
  });
  if (error) throw error;
  const hashed = data?.properties?.hashed_token;
  if (!hashed) throw new Error("generateLink returned no hashed_token");
  return hashed;
}

/**
 * Make the account's recovery token look expired.
 *
 * GoTrue does not read `auth.one_time_tokens.expires_at` for the `token_hash`
 * path: setting it to the past still verifies (verified locally). What it does
 * read is `auth.users.recovery_sent_at` against the OTP window
 * (`GOTRUE_MAILER_OTP_EXP`, 3600s locally), so the request timestamp is moved
 * two hours back. The statement runs against the LOCAL stack only --
 * `supabase db query` targets local by default and `--remote` is never passed.
 */
function expireRecoveryToken(email: string) {
  const sql = `update auth.users set recovery_sent_at = now() - interval '2 hours' where email = '${email}';`;
  const out = execFileSync(
    path.join(repoRoot, "node_modules/.bin/supabase"),
    ["db", "query", sql, "--output-format", "text"],
    { cwd: repoRoot, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  if (!/UPDATE 1/.test(out)) {
    throw new Error(`Expected to expire exactly one recovery request, got: ${out.trim()}`);
  }
}

/** Fill the reset form and submit it. */
async function submitReset(page: Page, tokenHash: string, password: string) {
  await goto(page, `/reset-password?token_hash=${encodeURIComponent(tokenHash)}`);
  await page.fill('input[id="reset-password"]', password);
  await page.fill('input[id="reset-confirm-password"]', password);
  await page.click('button:has-text("Reset password")');
}

/** True when the password signs the account in. */
async function signsIn(email: string, password: string) {
  const { error } = await anonSupabase.auth.signInWithPassword({ email, password });
  return error === null;
}

/** Read the body of the newest password-reset email for `email` from Mailpit. */
async function readResetEmailBody(email: string): Promise<string> {
  const list = (await (await fetch("http://127.0.0.1:54324/api/v1/messages")).json()) as {
    messages?: { ID: string; Subject?: string; To?: { Address?: string }[] }[];
  };
  const match = (list.messages ?? []).find(
    (m) =>
      (m.To ?? []).some((t) => t.Address === email) &&
      (m.Subject ?? "").toLowerCase().includes("reset"),
  );
  if (!match) throw new Error(`No password-reset email for ${email} in Mailpit`);
  const full = (await (
    await fetch(`http://127.0.0.1:54324/api/v1/message/${match.ID}`)
  ).json()) as {
    Text?: string;
  };
  return full.Text ?? "";
}

test.describe("Password recovery (local Supabase + Mailpit)", () => {
  test("a valid recovery token sets the new password and the new password signs in", async ({
    page,
  }) => {
    const email = uniqueEmail("pwreset-ok");
    const user = await createTestUser(email, OLD_PASSWORD);
    let testError;
    try {
      const tokenHash = await recoveryTokenHash(email);

      await submitReset(page, tokenHash, NEW_PASSWORD);

      // Verifying the token signs the browser in, so the app routes away from
      // the reset form (an incomplete profile goes to /onboarding). The
      // password change itself is confirmed against the auth server below.
      await expect(page.getByRole("button", { name: "Sign out" }).first()).toBeVisible();

      // The password really changed: the new one signs in, the old one does not.
      expect(await signsIn(email, NEW_PASSWORD)).toBe(true);
      expect(await signsIn(email, OLD_PASSWORD)).toBe(false);
    } catch (err) {
      testError = err;
    } finally {
      await cleanupOrReport(testError, () => deleteTestUser(user.id));
    }
  });

  test("an expired recovery token is rejected and the password is unchanged", async ({ page }) => {
    const email = uniqueEmail("pwreset-expired");
    const user = await createTestUser(email, OLD_PASSWORD);
    let testError;
    try {
      const tokenHash = await recoveryTokenHash(email);
      expireRecoveryToken(email);

      await submitReset(page, tokenHash, NEW_PASSWORD);

      // The token is refused: an error is shown and no success state appears.
      await expect(page.getByRole("alert")).toBeVisible();
      await expect(page.getByRole("heading", { name: "Password updated" })).toHaveCount(0);

      // The old password still works, so nothing was changed.
      expect(await signsIn(email, OLD_PASSWORD)).toBe(true);
      expect(await signsIn(email, NEW_PASSWORD)).toBe(false);
    } catch (err) {
      testError = err;
    } finally {
      await cleanupOrReport(testError, () => deleteTestUser(user.id));
    }
  });

  test("a recovery token cannot be used a second time", async ({ browser }) => {
    const email = uniqueEmail("pwreset-reuse");
    const user = await createTestUser(email, OLD_PASSWORD);
    let ctx;
    let ctx2;
    let testError;
    try {
      const tokenHash = await recoveryTokenHash(email);

      // First use succeeds.
      ctx = await browser.newContext();
      const page = await ctx.newPage();
      await submitReset(page, tokenHash, NEW_PASSWORD);
      await expect(page.getByRole("button", { name: "Sign out" }).first()).toBeVisible();
      expect(await signsIn(email, NEW_PASSWORD)).toBe(true);

      // Second use of the same link is refused. A fresh context is used because
      // the first attempt left this browser signed in, and a signed-in visitor
      // is routed away from the reset form.
      ctx2 = await browser.newContext();
      const page2 = await ctx2.newPage();
      await submitReset(page2, tokenHash, NEW_PASSWORD);
      await expect(page2.getByRole("alert")).toBeVisible();
      await expect(page2.getByRole("heading", { name: "Password updated" })).toHaveCount(0);

      // The password from the first use still works and was not changed again.
      expect(await signsIn(email, NEW_PASSWORD)).toBe(true);
    } catch (err) {
      testError = err;
    } finally {
      if (ctx) await ctx.close();
      if (ctx2) await ctx2.close();
      await cleanupOrReport(testError, () => deleteTestUser(user.id));
    }
  });

  test.fixme("the emailed recovery link opens the reset form and sets a new password (needs an authorized fix)", async ({
    page,
  }) => {
    const email = uniqueEmail("pwreset-email");
    const user = await createTestUser(email, OLD_PASSWORD);
    let testError;
    try {
      // The app's own forgot-password page sends the email.
      await goto(page, "/forgot-password");
      await page.fill('input[id="forgot-email"]', email);
      await page.click('button:has-text("Send reset link")');
      await expect(page.getByText(/link is on its way/i).first()).toBeVisible();

      const body = await readResetEmailBody(email);
      const link = body.match(/https?:\/\/\S+\)/)?.[0] ?? body.match(/https?:\/\/\S+/)?.[0];
      if (!link) throw new Error("No recovery link found in the email");

      // Following the emailed link must land on the app's reset form.
      // (Today the link carries GoTrue's `token=` form and a redirect target
      // the app's reset page cannot use, so the navigation may fail or land
      // elsewhere; the URL assertion below is what reports the difference.)
      await page.goto(link).catch(() => undefined);
      await expect(page).toHaveURL(/\/reset-password/);
      await expect(page.getByRole("heading", { name: "Reset password" })).toBeVisible();

      await page.fill('input[id="reset-password"]', NEW_PASSWORD);
      await page.fill('input[id="reset-confirm-password"]', NEW_PASSWORD);
      await page.click('button:has-text("Reset password")');
      await expect(page.getByRole("heading", { name: "Password updated" })).toBeVisible();
      expect(await signsIn(email, NEW_PASSWORD)).toBe(true);
    } catch (err) {
      testError = err;
    } finally {
      await cleanupOrReport(testError, () => deleteTestUser(user.id));
    }
  });
});
