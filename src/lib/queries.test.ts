import { describe, expect, it, vi, beforeEach, afterEach } from "vitest";
import { renderHook, act, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import React from "react";

import { normalizeEmail } from "./queries";

// ---------------------------------------------------------------------------
// Mock Supabase client
// ---------------------------------------------------------------------------

const mockIs = vi.fn();
const mockSelect = vi.fn(() => ({ is: mockIs }));
const mockUpdate = vi.fn(() => ({ eq: mockEq }));
const mockEq = vi.fn(() => ({ error: null }));
const mockFrom = vi.fn(() => ({
  select: mockSelect,
  update: mockUpdate,
})) as any;

const mockAssertPasswordNotBreached = vi.hoisted(() => vi.fn());
const mockSignUp = vi.hoisted(() => vi.fn().mockResolvedValue({ data: null, error: null }));
const mockUpdateUser = vi.hoisted(() => vi.fn().mockResolvedValue({ error: null }));
const mockSignInWithPassword = vi.hoisted(() => vi.fn().mockResolvedValue({ error: null }));
const mockSignInWithOtp = vi.hoisted(() => vi.fn().mockResolvedValue({ error: null }));
const mockResetPasswordForEmail = vi.hoisted(() => vi.fn().mockResolvedValue({ error: null }));
const mockVerifyOtp = vi.hoisted(() => vi.fn().mockResolvedValue({ data: null, error: null }));
const mockGetSession = vi.hoisted(() =>
  vi.fn().mockResolvedValue({ data: { session: null }, error: null }),
);
const mockRpc = vi.hoisted(() => vi.fn());
const mockEnforceAuthRateLimit = vi.hoisted(() => vi.fn().mockResolvedValue({ allowed: true }));
const mockOAuthRedirectUrl = vi.hoisted(() => vi.fn(() => "http://localhost/login"));
const mockEmailRedirectUrl = vi.hoisted(() => vi.fn(() => "https://clubset.vercel.app/login"));
const mockPasswordRecoveryRedirectUrl = vi.hoisted(() =>
  vi.fn(() => "https://clubset.vercel.app/reset-password"),
);

vi.mock("@/lib/security/passwords", () => ({
  assertPasswordNotBreached: mockAssertPasswordNotBreached,
  BREACHED_PASSWORD_MESSAGE:
    "This password has appeared in a known data breach. Please choose a different password.",
  PASSWORD_CHECK_UNAVAILABLE_MESSAGE:
    "We couldn't verify this password right now. Please try again.",
}));

vi.mock("@/lib/security/auth-rate-limit.functions", () => ({
  enforceAuthRateLimit: mockEnforceAuthRateLimit,
  RATE_LIMITED_MESSAGE: "Too many requests. Please wait a moment and try again.",
}));

vi.mock("@/lib/auth/oauth", () => ({
  OAUTH_PROVIDER: "google",
  oauthRedirectUrl: mockOAuthRedirectUrl,
  emailRedirectUrl: mockEmailRedirectUrl,
  passwordRecoveryRedirectUrl: mockPasswordRecoveryRedirectUrl,
}));

vi.mock("@/lib/supabase/client", () => ({
  getSupabaseClient: vi.fn(() => ({
    from: mockFrom,
    rpc: mockRpc,
    auth: {
      signUp: mockSignUp,
      updateUser: mockUpdateUser,
      signInWithPassword: mockSignInWithPassword,
      signInWithOtp: mockSignInWithOtp,
      resetPasswordForEmail: mockResetPasswordForEmail,
      verifyOtp: mockVerifyOtp,
      getSession: mockGetSession,
    },
  })),
}));

import { getSupabaseClient } from "@/lib/supabase/client";
import {
  BREACHED_PASSWORD_MESSAGE,
  PASSWORD_CHECK_UNAVAILABLE_MESSAGE,
} from "@/lib/security/passwords";
import { captureRecoveryTokenFromUrl, clearRecoverySession, isRecoverySession } from "@/lib/auth/recovery-session";
import {
  useNotifications,
  useUnreadNotificationCount,
  useMarkNotificationRead,
  useSignUp,
  useSignIn,
  useAdminLogin,
  useChangePassword,
  useForgotPassword,
  useResetPassword,
  normalizeAuthError,
  useGoogleSignIn,
} from "./queries";

const mockedGetSupabaseClient = vi.mocked(getSupabaseClient);
const mockedEnforceAuthRateLimit = vi.mocked(mockEnforceAuthRateLimit);
const mockedOAuthRedirectUrl = vi.mocked(mockOAuthRedirectUrl);

function makeWrapper(queryClient: QueryClient) {
  return ({ children }: { children: React.ReactNode }) =>
    React.createElement(QueryClientProvider, { client: queryClient }, children);
}

beforeEach(() => {
  vi.clearAllMocks();
  mockIs.mockReturnValue({ count: 3, error: null });
  mockSelect.mockReturnValue({ is: mockIs });
  mockFrom.mockReturnValue({
    select: mockSelect,
    update: mockUpdate,
  });
  mockUpdate.mockReturnValue({ eq: mockEq });
  mockEq.mockReturnValue({ error: null });
  mockRpc.mockResolvedValue({ data: true, error: null });
  mockedGetSupabaseClient.mockReturnValue({
    from: mockFrom,
    rpc: mockRpc,
    auth: {
      signUp: mockSignUp,
      updateUser: mockUpdateUser,
      signInWithPassword: mockSignInWithPassword,
      signInWithOtp: mockSignInWithOtp,
      resetPasswordForEmail: mockResetPasswordForEmail,
      verifyOtp: mockVerifyOtp,
      getSession: mockGetSession,
    },
  } as any);
});

afterEach(() => {
  vi.restoreAllMocks();
});

// ---------------------------------------------------------------------------
// normalizeEmail (existing tests)
// ---------------------------------------------------------------------------

describe("normalizeEmail", () => {
  it("lowercases an uppercase email", () => {
    expect(normalizeEmail("USER@SCHOOL.EDU")).toBe("user@school.edu");
  });

  it("lowercases a mixed-case email", () => {
    expect(normalizeEmail("User.Name@School.Edu")).toBe("user.name@school.edu");
  });

  it("trims leading and trailing whitespace", () => {
    expect(normalizeEmail("  user@school.edu  ")).toBe("user@school.edu");
  });

  it("trims and lowercases combined", () => {
    expect(normalizeEmail("  USER@SCHOOL.EDU  ")).toBe("user@school.edu");
  });

  it("leaves an already-normalized email unchanged", () => {
    expect(normalizeEmail("user@school.edu")).toBe("user@school.edu");
  });

  it("returns an empty string for empty input", () => {
    expect(normalizeEmail("")).toBe("");
  });

  it("trims whitespace-only input to an empty string", () => {
    expect(normalizeEmail("   ")).toBe("");
  });
});

// ---------------------------------------------------------------------------
// useUnreadNotificationCount
// ---------------------------------------------------------------------------

describe("useUnreadNotificationCount", () => {
  it("returns the unread count from the database", async () => {
    mockIs.mockReturnValue({ count: 3, error: null });
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });
    const wrapper = makeWrapper(queryClient);

    const { result } = renderHook(() => useUnreadNotificationCount(), {
      wrapper,
    });

    await waitFor(() => expect(result.current.isLoading).toBe(false));

    expect(result.current.data).toBe(3);
    expect(mockFrom).toHaveBeenCalledWith("notifications");
    expect(mockSelect).toHaveBeenCalledWith("*", {
      count: "exact",
      head: true,
    });
    expect(mockIs).toHaveBeenCalledWith("read_at", null);
  });

  it("returns zero when the database reports no unread notifications", async () => {
    mockIs.mockReturnValue({ count: 0, error: null });
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });
    const wrapper = makeWrapper(queryClient);

    const { result } = renderHook(() => useUnreadNotificationCount(), {
      wrapper,
    });

    await waitFor(() => expect(result.current.isLoading).toBe(false));

    expect(result.current.data).toBe(0);
  });

  it("returns zero when count is null", async () => {
    mockIs.mockReturnValue({ count: null, error: null });
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });
    const wrapper = makeWrapper(queryClient);

    const { result } = renderHook(() => useUnreadNotificationCount(), {
      wrapper,
    });

    await waitFor(() => expect(result.current.isLoading).toBe(false));

    expect(result.current.data).toBe(0);
  });

  it("does not fetch full notification records (head-only count query)", async () => {
    mockIs.mockReturnValue({ count: 5, error: null });
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });
    const wrapper = makeWrapper(queryClient);

    const { result } = renderHook(() => useUnreadNotificationCount(), {
      wrapper,
    });

    await waitFor(() => expect(result.current.isLoading).toBe(false));

    // `head: true` means no data rows are requested
    expect(mockSelect).toHaveBeenCalledWith("*", {
      count: "exact",
      head: true,
    });
  });

  it("throws on database error", async () => {
    mockIs.mockReturnValue({ count: null, error: new Error("DB down") });
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });
    const wrapper = makeWrapper(queryClient);

    const { result } = renderHook(() => useUnreadNotificationCount(), {
      wrapper,
    });

    await waitFor(() => expect(result.current.isError).toBe(true));

    expect(result.current.error).toBeInstanceOf(Error);
    expect((result.current.error as Error).message).toBe("DB down");
  });
});

// ---------------------------------------------------------------------------
// useMarkNotificationRead invalidation
// ---------------------------------------------------------------------------

describe("useMarkNotificationRead invalidation", () => {
  it("invalidates both the full-list and unread-count query keys", async () => {
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });

    const invalidateSpy = vi.spyOn(queryClient, "invalidateQueries");
    const wrapper = makeWrapper(queryClient);

    const { result } = renderHook(() => useMarkNotificationRead(), {
      wrapper,
    });

    await act(async () => {
      await result.current.mutateAsync("notif-123");
    });

    expect(mockUpdate).toHaveBeenCalledWith({ read_at: expect.any(String) });
    expect(mockEq).toHaveBeenCalledWith("id", "notif-123");

    // Both keys must be invalidated so the badge and the full list stay in sync.
    expect(invalidateSpy).toHaveBeenCalledWith({
      queryKey: ["notifications"],
    });
    expect(invalidateSpy).toHaveBeenCalledWith({
      queryKey: ["notifications", "unread-count"],
    });
  });
});

// ---------------------------------------------------------------------------
// Leaked-password guard wiring: signup and password change
// ---------------------------------------------------------------------------

describe("useSignUp runs assertPasswordNotBreached before Supabase Auth", () => {
  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  beforeEach(() => {
    mockAssertPasswordNotBreached.mockResolvedValue(undefined);
    mockSignUp.mockResolvedValue({ data: null, error: null });
  });

  it("calls the HIBP guard before signUp and proceeds when the password is not breached", async () => {
    const { result } = renderHook(() => useSignUp(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "student@school.edu",
        password: "a-long-unique-passphrase",
      });
    });

    expect(mockAssertPasswordNotBreached).toHaveBeenCalledWith("a-long-unique-passphrase");
    expect(mockSignUp).toHaveBeenCalled();
    // The guard must complete before Supabase Auth is asked to create the account.
    expect(mockAssertPasswordNotBreached.mock.invocationCallOrder[0]!).toBeLessThan(
      mockSignUp.mock.invocationCallOrder[0]!,
    );
  });

  it("rejects signup and never calls signUp when the password is breached", async () => {
    mockAssertPasswordNotBreached.mockRejectedValue(
      new Error(
        "This password has appeared in a known data breach. Please choose a different password.",
      ),
    );

    const { result } = renderHook(() => useSignUp(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({
          email: "student@school.edu",
          password: "password",
        });
      }),
    ).rejects.toThrow();

    expect(mockAssertPasswordNotBreached).toHaveBeenCalled();
    expect(mockSignUp).not.toHaveBeenCalled();
  });
});

describe("useChangePassword runs assertPasswordNotBreached before updateUser", () => {
  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  beforeEach(() => {
    mockAssertPasswordNotBreached.mockResolvedValue(undefined);
    mockUpdateUser.mockResolvedValue({ error: null });
  });

  it("calls the HIBP guard before updateUser and proceeds when the password is not breached", async () => {
    const { result } = renderHook(() => useChangePassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({ password: "a-long-unique-passphrase" });
    });

    expect(mockAssertPasswordNotBreached).toHaveBeenCalledWith("a-long-unique-passphrase");
    expect(mockUpdateUser).toHaveBeenCalledWith({ password: "a-long-unique-passphrase" });
    expect(mockAssertPasswordNotBreached.mock.invocationCallOrder[0]!).toBeLessThan(
      mockUpdateUser.mock.invocationCallOrder[0]!,
    );
  });

  it("rejects the password change and never calls updateUser when the password is breached", async () => {
    mockAssertPasswordNotBreached.mockRejectedValue(
      new Error(
        "This password has appeared in a known data breach. Please choose a different password.",
      ),
    );

    const { result } = renderHook(() => useChangePassword(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({ password: "password" });
      }),
    ).rejects.toThrow();

    expect(mockAssertPasswordNotBreached).toHaveBeenCalled();
    expect(mockUpdateUser).not.toHaveBeenCalled();
  });
});

// ---------------------------------------------------------------------------
// Rate limiting on signup
// ---------------------------------------------------------------------------

describe("useSignUp rate limiting", () => {
  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  beforeEach(() => {
    mockAssertPasswordNotBreached.mockResolvedValue(undefined);
    mockSignUp.mockResolvedValue({ data: null, error: null });
    mockedEnforceAuthRateLimit.mockResolvedValue({ allowed: true });
  });

  it("calls enforceAuthRateLimit before signUp", async () => {
    const { result } = renderHook(() => useSignUp(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "student@school.edu",
        password: "a-long-unique-passphrase",
      });
    });

    expect(mockedEnforceAuthRateLimit).toHaveBeenCalledWith({
      data: { email: "student@school.edu", operation: "signup" },
    });
    expect(mockedEnforceAuthRateLimit.mock.invocationCallOrder[0]!).toBeLessThan(
      mockAssertPasswordNotBreached.mock.invocationCallOrder[0]!,
    );
  });

  it("rejects signup and never calls signUp when rate limited", async () => {
    mockedEnforceAuthRateLimit.mockResolvedValue({ allowed: false });

    const { result } = renderHook(() => useSignUp(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({
          email: "student@school.edu",
          password: "a-long-unique-passphrase",
        });
      }),
    ).rejects.toThrow("Too many requests. Please wait a moment and try again.");

    expect(mockedEnforceAuthRateLimit).toHaveBeenCalled();
    expect(mockAssertPasswordNotBreached).not.toHaveBeenCalled();
    expect(mockSignUp).not.toHaveBeenCalled();
  });
});

// ---------------------------------------------------------------------------
// useGoogleSignIn
// ---------------------------------------------------------------------------

describe("useGoogleSignIn", () => {
  const mockSignInWithOAuth = vi.fn().mockResolvedValue({ error: null });

  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  beforeEach(() => {
    mockSignInWithOAuth.mockClear();
    mockedOAuthRedirectUrl.mockReturnValue("http://localhost/login");
    mockedGetSupabaseClient.mockReturnValue({
      auth: { signInWithOAuth: mockSignInWithOAuth },
    } as any);
  });

  it("calls signInWithOAuth with provider google and the default redirect URL", async () => {
    const { result } = renderHook(() => useGoogleSignIn(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync();
    });

    expect(mockedOAuthRedirectUrl).toHaveBeenCalledWith();
    expect(mockSignInWithOAuth).toHaveBeenCalledWith({
      provider: "google",
      options: {
        redirectTo: "http://localhost/login",
        queryParams: { prompt: "select_account" },
      },
    });
  });

  it("uses an override redirect URL when supplied", async () => {
    const { result } = renderHook(() => useGoogleSignIn(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({ redirectTo: "https://clubset.lovable.app/login?tab=admin" });
    });

    expect(mockSignInWithOAuth).toHaveBeenCalledWith({
      provider: "google",
      options: {
        redirectTo: "https://clubset.lovable.app/login?tab=admin",
        queryParams: { prompt: "select_account" },
      },
    });
  });

  it("rejects when Supabase cannot start the OAuth flow", async () => {
    mockSignInWithOAuth.mockResolvedValue({ error: new Error("OAuth provider not configured") });

    const { result } = renderHook(() => useGoogleSignIn(), { wrapper });

    await expect(act(async () => await result.current.mutateAsync())).rejects.toThrow(
      "OAuth provider not configured",
    );
  });
});

// ---------------------------------------------------------------------------
// normalizeAuthError
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// CAPTCHA token forwarding: every protected Auth call must carry the token
// ---------------------------------------------------------------------------

describe("CAPTCHA tokens reach Supabase Auth", () => {
  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  beforeEach(() => {
    mockAssertPasswordNotBreached.mockResolvedValue(undefined);
    mockEnforceAuthRateLimit.mockResolvedValue({ allowed: true });
    mockSignUp.mockResolvedValue({ data: null, error: null });
    mockSignInWithPassword.mockResolvedValue({ error: null });
    mockSignInWithOtp.mockResolvedValue({ error: null });
    mockRpc.mockResolvedValue({ data: true, error: null });
  });

  it("forwards the token to signInWithPassword", async () => {
    const { result } = renderHook(() => useSignIn(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "student@school.edu",
        password: "a-long-unique-passphrase",
        captchaToken: "token-password",
      });
    });

    expect(mockSignInWithPassword).toHaveBeenCalledWith({
      email: "student@school.edu",
      password: "a-long-unique-passphrase",
      options: { captchaToken: "token-password" },
    });
  });

  it("forwards the token to signInWithOtp for a magic link", async () => {
    const { result } = renderHook(() => useSignIn(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "student@school.edu",
        captchaToken: "token-magic",
      });
    });

    expect(mockSignInWithOtp).toHaveBeenCalledWith({
      email: "student@school.edu",
      options: {
        shouldCreateUser: true,
        captchaToken: "token-magic",
        emailRedirectTo: "https://clubset.vercel.app/login",
      },
    });
  });

  it("forwards the token to signUp", async () => {
    const { result } = renderHook(() => useSignUp(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "student@school.edu",
        password: "a-long-unique-passphrase",
        captchaToken: "token-signup",
      });
    });

    expect(mockSignUp).toHaveBeenCalledWith({
      email: "student@school.edu",
      password: "a-long-unique-passphrase",
      options: {
        captchaToken: "token-signup",
        emailRedirectTo: "https://clubset.vercel.app/login",
      },
    });
  });

  it("forwards the token to the administrator activation email", async () => {
    const { result } = renderHook(() => useAdminLogin(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "teacher@school.edu",
        captchaToken: "token-admin",
      });
    });

    expect(mockSignInWithOtp).toHaveBeenCalledWith({
      email: "teacher@school.edu",
      options: {
        shouldCreateUser: true,
        captchaToken: "token-admin",
        emailRedirectTo: "https://clubset.vercel.app/login",
      },
    });
  });
});

// ---------------------------------------------------------------------------
// Email returns: every flow that sends a link must name the canonical origin
// ---------------------------------------------------------------------------

describe("email links return to the canonical origin", () => {
  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  beforeEach(() => {
    mockAssertPasswordNotBreached.mockResolvedValue(undefined);
    mockEnforceAuthRateLimit.mockResolvedValue({ allowed: true });
    mockSignUp.mockResolvedValue({ data: null, error: null });
    mockSignInWithOtp.mockResolvedValue({ error: null });
    mockRpc.mockResolvedValue({ data: true, error: null });
  });

  it("sends signup verification to the canonical /login", async () => {
    const { result } = renderHook(() => useSignUp(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "student@school.edu",
        password: "a-long-unique-passphrase",
      });
    });

    expect(mockSignUp).toHaveBeenCalledWith(
      expect.objectContaining({
        options: expect.objectContaining({ emailRedirectTo: "https://clubset.vercel.app/login" }),
      }),
    );
  });

  it("sends the magic link to the canonical /login", async () => {
    const { result } = renderHook(() => useSignIn(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({ email: "student@school.edu" });
    });

    expect(mockSignInWithOtp).toHaveBeenCalledWith(
      expect.objectContaining({
        options: expect.objectContaining({ emailRedirectTo: "https://clubset.vercel.app/login" }),
      }),
    );
  });

  it("sends the administrator activation link to the canonical /login", async () => {
    const { result } = renderHook(() => useAdminLogin(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({ email: "teacher@school.edu" });
    });

    expect(mockSignInWithOtp).toHaveBeenCalledWith(
      expect.objectContaining({
        options: expect.objectContaining({ emailRedirectTo: "https://clubset.vercel.app/login" }),
      }),
    );
  });
});

describe("normalizeAuthError", () => {
  it("maps 'already registered' to a generic sign-in prompt", () => {
    expect(normalizeAuthError(new Error("User already registered"))).toBe(
      "An account already exists for this email address. Please sign in instead.",
    );
    expect(normalizeAuthError(new Error("user already exists"))).toBe(
      "An account already exists for this email address. Please sign in instead.",
    );
  });

  it("maps invalid credentials to a generic message", () => {
    expect(normalizeAuthError(new Error("Invalid login credentials"))).toBe(
      "Unable to sign in. Please check your email and password.",
    );
    expect(normalizeAuthError(new Error("Incorrect password"))).toBe(
      "Unable to sign in. Please check your email and password.",
    );
  });

  it("maps unconfirmed email to a verification prompt", () => {
    expect(normalizeAuthError(new Error("Email not confirmed"))).toBe(
      "Please verify your email address before signing in. Check your inbox for the verification link.",
    );
  });

  it("maps rate-limit errors to the generic retry message", () => {
    expect(normalizeAuthError(new Error("Too many requests"))).toBe(
      "Too many requests. Please wait a moment and try again.",
    );
  });

  it("returns a generic message for unknown errors", () => {
    expect(normalizeAuthError(new Error("Some unexpected error"))).toBe(
      "Something went wrong. Please try again.",
    );
    expect(normalizeAuthError(null)).toBe("Something went wrong. Please try again.");
  });

  it("explains the password policy instead of hiding it behind the generic message", () => {
    // Exact message GoTrue returns for a password that fails the project policy.
    const upstream = new Error(
      "Password should contain at least one character of each: abcdefghijklmnopqrstuvwxyz, ABCDEFGHIJKLMNOPQRSTUVWXYZ, 0123456789.",
    );

    expect(normalizeAuthError(upstream)).toBe(
      "Please choose a stronger password with lower case and upper case letters and at least one number.",
    );
  });

  it("keeps the app's own actionable password messages intact", () => {
    expect(normalizeAuthError(new Error(BREACHED_PASSWORD_MESSAGE))).toBe(
      BREACHED_PASSWORD_MESSAGE,
    );
    expect(normalizeAuthError(new Error(PASSWORD_CHECK_UNAVAILABLE_MESSAGE))).toBe(
      PASSWORD_CHECK_UNAVAILABLE_MESSAGE,
    );
  });

  it("reports a failed human check without echoing upstream captcha text", () => {
    expect(
      normalizeAuthError(
        new Error("captcha protection: request disallowed (invalid-input-response)"),
      ),
    ).toBe("The human check could not be completed. Please complete the check and try again.");

    // The exact message the hosted Auth server returned on 2026-11-15 when a
    // protected call arrived with no token at all.
    expect(
      normalizeAuthError(
        new Error("captcha protection: request disallowed (no captcha_token found)"),
      ),
    ).toBe("The human check could not be completed. Please complete the check and try again.");
  });

  it("reports an unreachable auth server as a connection problem", () => {
    expect(normalizeAuthError(new TypeError("Failed to fetch"))).toBe(
      "We couldn't reach the sign-in service. Check your connection and try again.",
    );
  });
});

// ---------------------------------------------------------------------------
// useForgotPassword: sends a password-reset email, rate-limited, neutral
// ---------------------------------------------------------------------------

describe("useForgotPassword", () => {
  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  beforeEach(() => {
    mockEnforceAuthRateLimit.mockResolvedValue({ allowed: true });
    mockResetPasswordForEmail.mockResolvedValue({ error: null });
  });

  it("rate-limits before calling resetPasswordForEmail", async () => {
    const { result } = renderHook(() => useForgotPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({ email: "student@school.edu" });
    });

    expect(mockedEnforceAuthRateLimit).toHaveBeenCalledWith({
      data: { email: "student@school.edu", operation: "password_reset" },
    });
    expect(mockedEnforceAuthRateLimit.mock.invocationCallOrder[0]!).toBeLessThan(
      mockResetPasswordForEmail.mock.invocationCallOrder[0]!,
    );
  });

  it("calls resetPasswordForEmail with the normalized email and the reset form", async () => {
    const { result } = renderHook(() => useForgotPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({ email: "  Student@School.Edu  " });
    });

    expect(mockResetPasswordForEmail).toHaveBeenCalledWith("student@school.edu", {
      redirectTo: "https://clubset.vercel.app/reset-password",
    });
  });

  it("resolves successfully even when the email has no account (no enumeration)", async () => {
    const { result } = renderHook(() => useForgotPassword(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({ email: "unknown@school.edu" });
      }),
    ).resolves.toBeUndefined();
    expect(mockResetPasswordForEmail).toHaveBeenCalled();
  });

  it("rejects and never calls resetPasswordForEmail when rate limited", async () => {
    mockEnforceAuthRateLimit.mockResolvedValue({ allowed: false });

    const { result } = renderHook(() => useForgotPassword(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({ email: "student@school.edu" });
      }),
    ).rejects.toThrow("Too many requests. Please wait a moment and try again.");

    expect(mockResetPasswordForEmail).not.toHaveBeenCalled();
  });

  it("forwards the Turnstile captcha token to resetPasswordForEmail", async () => {
    const { result } = renderHook(() => useForgotPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        email: "student@school.edu",
        captchaToken: "token-reset",
      });
    });

    expect(mockResetPasswordForEmail).toHaveBeenCalledWith("student@school.edu", {
      redirectTo: "https://clubset.vercel.app/reset-password",
      captchaToken: "token-reset",
    });
  });
});

// ---------------------------------------------------------------------------
// useResetPassword: verifies recovery OTP then updates the password
// ---------------------------------------------------------------------------

describe("useResetPassword", () => {
  const wrapper = makeWrapper(
    new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    }),
  );

  /** A session shaped like the one GoTrue hands back. */
  function fakeSession(accessToken: string) {
    return {
      access_token: accessToken,
      refresh_token: `refresh-${accessToken}`,
      token_type: "bearer" as const,
      expires_in: 3600,
      expires_at: Math.floor(Date.now() / 1000) + 3600,
      user: {
        id: "user-1",
        email: "student@school.edu",
        app_metadata: {},
        user_metadata: {},
        aud: "authenticated",
        created_at: new Date().toISOString(),
      },
    };
  }

  beforeEach(() => {
    mockAssertPasswordNotBreached.mockResolvedValue(undefined);
    mockVerifyOtp.mockResolvedValue({
      data: { user: null, session: fakeSession("otp-session") },
      error: null,
    });
    mockUpdateUser.mockResolvedValue({ error: null });
    mockGetSession.mockResolvedValue({
      data: { session: fakeSession("otp-session") },
      error: null,
    });
    clearRecoverySession();
  });

  it("verifies the recovery OTP before calling updateUser", async () => {
    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        token_hash: "abc123",
        password: "a-long-unique-passphrase",
      });
    });

    expect(mockVerifyOtp).toHaveBeenCalledWith({ token_hash: "abc123", type: "recovery" });
    expect(mockVerifyOtp.mock.invocationCallOrder[0]!).toBeLessThan(
      mockUpdateUser.mock.invocationCallOrder[0]!,
    );
  });

  it("calls updateUser with the new password after successful OTP verification", async () => {
    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        token_hash: "abc123",
        password: "a-long-unique-passphrase",
      });
    });

    expect(mockUpdateUser).toHaveBeenCalledWith({ password: "a-long-unique-passphrase" });
  });

  it("clears the recovery marker once the password has changed", async () => {
    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        token_hash: "abc123",
        password: "a-long-unique-passphrase",
      });
    });

    expect(mockUpdateUser).toHaveBeenCalledWith({ password: "a-long-unique-passphrase" });
    // The recovery marker is consumed: a second change on the same page is rejected.
    expect(isRecoverySession(fakeSession("otp-session"))).toBe(false);
  });

  it("runs the breach check before updateUser", async () => {
    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({
        token_hash: "abc123",
        password: "a-long-unique-passphrase",
      });
    });

    expect(mockAssertPasswordNotBreached).toHaveBeenCalledWith("a-long-unique-passphrase");
    expect(mockAssertPasswordNotBreached.mock.invocationCallOrder[0]!).toBeLessThan(
      mockUpdateUser.mock.invocationCallOrder[0]!,
    );
  });

  it("rejects and never calls updateUser when OTP verification fails", async () => {
    mockVerifyOtp.mockResolvedValue({ data: null, error: new Error("Invalid token") });

    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({
          token_hash: "bad-token",
          password: "a-long-unique-passphrase",
        });
      }),
    ).rejects.toThrow("Invalid token");

    expect(mockUpdateUser).not.toHaveBeenCalled();
  });

  it("rejects and never calls updateUser when the password is breached", async () => {
    mockAssertPasswordNotBreached.mockRejectedValue(
      new Error(
        "This password has appeared in a known data breach. Please choose a different password.",
      ),
    );

    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({
          token_hash: "abc123",
          password: "password",
        });
      }),
    ).rejects.toThrow();

    expect(mockVerifyOtp).toHaveBeenCalled();
    expect(mockUpdateUser).not.toHaveBeenCalled();
  });

  it("changes the password from the recovery session the emailed link created", async () => {
    // The emailed link returns with the session in the URL fragment; the
    // client turns it into a session and clears the fragment.
    captureRecoveryTokenFromUrl(
      "http://127.0.0.1:8080/reset-password#access_token=emailed-token&type=recovery",
    );
    mockGetSession.mockResolvedValue({
      data: { session: fakeSession("emailed-token") },
      error: null,
    });

    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await act(async () => {
      await result.current.mutateAsync({ password: "a-long-unique-passphrase" });
    });

    // No token_hash to verify: the emailed link already established the session.
    expect(mockVerifyOtp).not.toHaveBeenCalled();
    expect(mockUpdateUser).toHaveBeenCalledWith({ password: "a-long-unique-passphrase" });
  });

  it("refuses to change the password from an ordinary signed-in session", async () => {
    mockGetSession.mockResolvedValue({
      data: { session: fakeSession("ordinary-token") },
      error: null,
    });

    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({ password: "a-long-unique-passphrase" });
      }),
    ).rejects.toThrow(/invalid or has expired/i);

    expect(mockUpdateUser).not.toHaveBeenCalled();
  });

  it("refuses to change the password when there is no session at all", async () => {
    mockGetSession.mockResolvedValue({ data: { session: null }, error: null });

    const { result } = renderHook(() => useResetPassword(), { wrapper });

    await expect(
      act(async () => {
        await result.current.mutateAsync({ password: "a-long-unique-passphrase" });
      }),
    ).rejects.toThrow(/invalid or has expired/i);

    expect(mockUpdateUser).not.toHaveBeenCalled();
  });
});
