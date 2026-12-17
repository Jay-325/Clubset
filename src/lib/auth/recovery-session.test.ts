import { beforeEach, describe, expect, it } from "vitest";
import type { Session } from "@supabase/supabase-js";

import {
  captureRecoveryTokenFromUrl,
  clearRecoverySession,
  isRecoverySession,
  markRecoverySession,
} from "./recovery-session";

function session(accessToken: string, userId = "user-1"): Session {
  return {
    access_token: accessToken,
    refresh_token: `refresh-${accessToken}`,
    token_type: "bearer",
    expires_in: 3600,
    expires_at: Math.floor(Date.now() / 1000) + 3600,
    user: { id: userId },
  } as unknown as Session;
}

beforeEach(() => {
  clearRecoverySession();
});

describe("captureRecoveryTokenFromUrl", () => {
  it("captures the access token of a recovery link", () => {
    captureRecoveryTokenFromUrl(
      "http://127.0.0.1:8080/reset-password#access_token=recovery-token&type=recovery",
    );

    expect(isRecoverySession(session("recovery-token"))).toBe(true);
  });

  it("keeps the query string out of the capture", () => {
    captureRecoveryTokenFromUrl(
      "http://127.0.0.1:8080/reset-password?token_hash=abc#access_token=recovery-token&type=recovery",
    );

    expect(isRecoverySession(session("recovery-token"))).toBe(true);
  });

  it("ignores a fragment that is not a recovery link", () => {
    captureRecoveryTokenFromUrl(
      "http://127.0.0.1:8080/login#access_token=magic-token&type=magiclink",
    );

    expect(isRecoverySession(session("magic-token"))).toBe(false);
  });

  it("ignores a fragment that carries no access token", () => {
    captureRecoveryTokenFromUrl(
      "http://127.0.0.1:8080/reset-password#error=access_denied&error_code=otp_expired&type=recovery",
    );

    expect(isRecoverySession(session("anything"))).toBe(false);
  });

  it("ignores a URL with no fragment", () => {
    captureRecoveryTokenFromUrl("http://127.0.0.1:8080/reset-password");

    expect(isRecoverySession(session("anything"))).toBe(false);
  });
});

describe("isRecoverySession", () => {
  it("is false when no recovery link was captured", () => {
    expect(isRecoverySession(session("ordinary-token"))).toBe(false);
  });

  it("is false for a null session", () => {
    expect(isRecoverySession(null)).toBe(false);
  });

  it("is false for an ordinary signed-in session", () => {
    captureRecoveryTokenFromUrl(
      "http://127.0.0.1:8080/reset-password#access_token=recovery-token&type=recovery",
    );

    expect(isRecoverySession(session("ordinary-token"))).toBe(false);
  });
});

describe("markRecoverySession", () => {
  it("marks the session the recovery flow just verified", () => {
    markRecoverySession(session("verified-token"));

    expect(isRecoverySession(session("verified-token"))).toBe(true);
    expect(isRecoverySession(session("other-token"))).toBe(false);
  });
});

describe("clearRecoverySession", () => {
  it("stops treating the session as a recovery session", () => {
    markRecoverySession(session("verified-token"));
    clearRecoverySession();

    expect(isRecoverySession(session("verified-token"))).toBe(false);
  });
});
