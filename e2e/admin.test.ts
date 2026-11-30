import { test, expect } from "@playwright/test";
import { goto } from "./helpers";

test.describe("Administration", () => {
  test("admin login shows neutral confirmation (no email enumeration)", async ({ page }) => {
    await goto(page, "/login?tab=admin");

    // Enter an allowlisted address
    await page.fill('input[id="admin-email"]', "admin.one@example.invalid");
    await page.click('button:has-text("Send activation link")');

    // Wait for the mutation to complete and notice to appear
    await expect(page.getByText(/activation link is on its way/i)).toBeVisible({
      timeout: 10000,
    });
    await expect(page.getByRole("alert")).toHaveCount(0);
  });

  test("admin login shows same neutral confirmation for non-allowlisted address", async ({
    page,
  }) => {
    await goto(page, "/login?tab=admin");

    // Enter a non-allowlisted address
    await page.fill('input[id="admin-email"]', "not-on-allowlist@clubset.test");
    await page.click('button:has-text("Send activation link")');

    // Same message either way - no oracle
    await expect(page.getByText(/activation link is on its way/i)).toBeVisible({
      timeout: 10000,
    });
    await expect(page.getByRole("alert")).toHaveCount(0);
  });

  test("admin-only routes redirect non-admins", async ({ page }) => {
    await page.goto("/admin");
    await expect(page).toHaveURL("/login");
  });
});
