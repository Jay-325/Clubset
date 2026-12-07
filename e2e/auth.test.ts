import { test, expect } from "@playwright/test";
import {
  goto,
  login,
  logout,
  createTestUser,
  deleteTestUser,
  uniqueEmail,
  expectProtectedRedirect,
} from "./helpers";

test.describe("Authentication", () => {
  const password = "E2eTest#9876!";

  test("login", async ({ page }) => {
    const email = uniqueEmail("student");
    const user = await createTestUser(email, password);
    try {
      await login(page, email, password);
      await expect(page).not.toHaveURL("/login");
    } finally {
      await deleteTestUser(user.id);
    }
  });

  test("logout and protected-route redirect", async ({ page }) => {
    const email = uniqueEmail("student");
    const user = await createTestUser(email, password);
    try {
      await login(page, email, password);
      await logout(page);
      await expect(page).toHaveURL(/\/login$/);
      await expectProtectedRedirect(page, "/my-clubs");
    } finally {
      await deleteTestUser(user.id);
    }
  });

  test("forgot-password shows neutral confirmation", async ({ page }) => {
    await goto(page, "/forgot-password");
    await page.fill('input[id="forgot-email"]', "no-such-user@clubset.test");
    await page.click('button:has-text("Send reset link")');
    // Neutral confirmation: identical whether the account exists or not.
    // The confirmation appears both as a toast and inline; assert on the first
    // (inline status message) and confirm no error alert is shown.
    await expect(page.getByText(/link is on its way/i).first()).toBeVisible();
    await expect(page.getByRole("alert")).toHaveCount(0);
  });

  test("reset-password rejects invalid token", async ({ page }) => {
    await goto(page, "/reset-password?token_hash=invalid-token");
    await page.fill('input[id="reset-password"]', "NewPass123!");
    await page.fill('input[id="reset-confirm-password"]', "NewPass123!");
    await page.click('button:has-text("Reset password")');

    // The recovery token is rejected: an error is surfaced, the password is not
    // changed, and the user is not signed in.
    await expect(page.getByRole("alert")).toBeVisible();
    await expect(page.getByText(/password updated/i)).toHaveCount(0);
    await expect(page).toHaveURL(/\/reset-password\?token_hash=invalid-token$/);
  });

  test("Turnstile not configured: auth forms submit without captcha", async ({ page }) => {
    await goto(page, "/login");
    // Turnstile widget should not render when no site key is configured.
    await expect(page.locator('[data-testid="turnstile-widget"]')).toHaveCount(0);
    // Form still submits (no captcha token sent) and the auth server rejects the
    // unknown credentials -- so the failure is about the password, not a captcha.
    await page.fill('input[id="student-email"]', "nonexistent@clubset.test");
    await page.fill('input[id="student-password"]', "wrongpassword");
    await page.click('button[type="submit"]:has-text("Continue")');
    await expect(
      page.getByText(/unable to sign in\. please check your email and password/i),
    ).toBeVisible();
    await expect(page).toHaveURL(/\/login/);
  });
});
