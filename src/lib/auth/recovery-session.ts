import type { Session } from "@supabase/supabase-js";

/**
 * Marks the browser session that a password-recovery link created.
 *
 * The emailed recovery link returns to the app with the session credentials in
 * the URL fragment (`#access_token=...&type=recovery`). The Supabase client
 * consumes that fragment and then clears it, so the app has to capture the
 * token before the client is created to tell a recovery session apart from an
 * ordinary signed-in session later on.
 *
 * The marker is deliberately the access token itself and nothing else:
 *
 *   * An ordinary signed-in session must NOT be able to change the password
 *     from /reset-password. "A session exists" is not proof that the session
 *     came from a recovery link.
 *   * The token is only ever compared, never trusted for authorization.
 *     GoTrue still validates the recovery OTP, its expiry and its single use;
 *     `updateUser()` still only ever changes the password of the session's own
 *     user.
 */

/** Access token of the recovery session, or null when there is none. */
let recoveryAccessToken: string | null = null;

/**
 * What the app says when a reset link cannot authorize a password change:
 * expired, already used, or never a recovery link at all.
 */
export const RECOVERY_LINK_INVALID_MESSAGE =
  "That reset link is invalid or has expired. Please request a new one.";

/**
 * Capture the recovery token from a URL fragment.
 *
 * Called before the Supabase client is created: the client clears the fragment
 * as soon as it has turned it into a session, and the marker has to survive
 * that.
 */
export function captureRecoveryTokenFromUrl(href: string): void {
  const hashStart = href.indexOf("#");
  if (hashStart === -1) return;

  const params = new URLSearchParams(href.slice(hashStart + 1));
  if (params.get("type") !== "recovery") return;

  const token = params.get("access_token");
  if (token) recoveryAccessToken = token;
}

/**
 * Mark a session as the recovery session.
 *
 * Used for the two flows that create one: the emailed link (the client's
 * PASSWORD_RECOVERY event) and the token_hash link (`verifyOtp`).
 */
export function markRecoverySession(session: Session): void {
  recoveryAccessToken = session.access_token;
}

/** True only for the session a recovery link created. */
export function isRecoverySession(session: Session | null | undefined): boolean {
  if (!session || !recoveryAccessToken) return false;
  return session.access_token === recoveryAccessToken;
}

/** Forget the recovery session, e.g. once the password has been changed. */
export function clearRecoverySession(): void {
  recoveryAccessToken = null;
}
