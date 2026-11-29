import { createFileRoute, Link, useSearch } from "@tanstack/react-router";
import { useEffect, useRef, useState } from "react";
import { Lock } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { TurnstileWidget, type TurnstileWidgetHandle } from "@/components/auth/turnstile-widget";
import { normalizeAuthError, useResetPassword } from "@/lib/queries";
import { cn } from "@/lib/utils";
import { FadeIn } from "@/components/ui/motion";
import { toast } from "sonner";

export const Route = createFileRoute("/reset-password")({
  validateSearch: (search: Record<string, unknown>): { token_hash?: string } => {
    const result: { token_hash?: string } = {};
    const t = search["token_hash"];
    if (typeof t === "string") {
      result.token_hash = t;
    }
    return result;
  },
  component: ResetPasswordPage,
});

function ResetPasswordPage() {
  const { token_hash } = Route.useSearch();
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [captchaToken, setCaptchaToken] = useState<string | null>(null);
  const captchaRef = useRef<TurnstileWidgetHandle>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [isVerified, setIsVerified] = useState(false);

  const resetPassword = useResetPassword();

  // A missing or malformed token cannot authorize a password change. Render
  // the form but it will fail at verification -- the user must start from
  // /forgot-password to get a valid recovery link.
  const hasToken =
    typeof token_hash === "string" && token_hash.length > 0 && !token_hash.includes(" ");

  const handleSubmit = async (event: React.FormEvent) => {
    event.preventDefault();

    if (password !== confirmPassword) {
      toast("Passwords do not match. Please try again.");
      return;
    }

    if (!hasToken) {
      toast("That reset link is invalid or missing. Request a new one.");
      return;
    }

    setIsSubmitting(true);

    try {
      await resetPassword.mutateAsync({
        token_hash,
        password,
      });
      setIsVerified(true);
      toast("Password updated. You can sign in now.");
    } catch {
      // Rendered from resetPassword.error below.
    } finally {
      setIsSubmitting(false);
      captchaRef.current?.reset();
    }
  };

  useEffect(() => {
    if (isVerified) {
      void setTimeout(() => {
        window.location.href = "/login";
      }, 1500);
    }
  }, [isVerified]);

  if (isVerified) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-background px-4">
        <Card className="w-full max-w-md">
          <CardHeader>
            <CardTitle className="text-2xl">Password updated</CardTitle>
            <CardDescription>Your password has been changed successfully.</CardDescription>
          </CardHeader>
          <CardContent className="text-center py-8">
            <p className="text-sm text-muted-foreground mb-4">
              You'll be redirected to sign in shortly.
            </p>
            <Button asChild className="w-full">
              <Link to="/login">Sign in</Link>
            </Button>
          </CardContent>
        </Card>
      </div>
    );
  }

  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <Card className="w-full max-w-md">
        <CardHeader>
          <CardTitle className="text-2xl">Reset password</CardTitle>
          <CardDescription>Choose a new password for your account.</CardDescription>
        </CardHeader>

        <CardContent>
          <FadeIn>
            <form onSubmit={handleSubmit} className="space-y-4">
              <div className="space-y-2">
                <Label htmlFor="reset-password">New password</Label>
                <Input
                  id="reset-password"
                  type="password"
                  required
                  autoComplete="new-password"
                  placeholder="••••••••"
                  value={password}
                  onChange={(event) => setPassword(event.target.value)}
                  disabled={isSubmitting || resetPassword.isPending}
                />
              </div>
              <div className="space-y-2">
                <Label htmlFor="reset-confirm-password">Confirm password</Label>
                <Input
                  id="reset-confirm-password"
                  type="password"
                  required
                  autoComplete="new-password"
                  placeholder="••••••••"
                  value={confirmPassword}
                  onChange={(event) => setConfirmPassword(event.target.value)}
                  disabled={isSubmitting || resetPassword.isPending}
                />
              </div>

              <TurnstileWidget ref={captchaRef} onToken={setCaptchaToken} />

              <Button
                type="submit"
                className="w-full"
                disabled={
                  isSubmitting ||
                  resetPassword.isPending ||
                  !hasToken ||
                  !password ||
                  !confirmPassword ||
                  password !== confirmPassword
                }
              >
                {isSubmitting || resetPassword.isPending ? <Lock className="mr-2 size-4" /> : null}
                Reset password
              </Button>

              {resetPassword.error ? (
                <p
                  role="alert"
                  className="form-message animate-in fade-in rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive duration-150"
                >
                  {normalizeAuthError(resetPassword.error)}
                </p>
              ) : null}

              {!hasToken && (
                <p
                  role="status"
                  className="rounded-md bg-muted px-3 py-2 text-sm text-muted-foreground animate-in fade-in"
                >
                  That reset link is invalid or missing. Please request a new one.
                </p>
              )}
            </form>
          </FadeIn>

          <p className="text-center text-sm text-muted-foreground mt-4">
            Don't have a reset link?{" "}
            <Link to="/forgot-password" className="font-medium underline underline-offset-4">
              Request one
            </Link>
          </p>
        </CardContent>
      </Card>
    </div>
  );
}
