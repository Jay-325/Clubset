import { createFileRoute, Link } from "@tanstack/react-router";
import { useRef, useState } from "react";
import { Mail } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { TurnstileWidget, type TurnstileWidgetHandle } from "@/components/auth/turnstile-widget";
import { normalizeAuthError, useForgotPassword } from "@/lib/queries";
import { cn } from "@/lib/utils";
import { FadeIn } from "@/components/ui/motion";
import { toast } from "sonner";

export const Route = createFileRoute("/forgot-password")({
  component: ForgotPasswordPage,
});

function ForgotPasswordPage() {
  const [email, setEmail] = useState("");
  const [captchaToken, setCaptchaToken] = useState<string | null>(null);
  const captchaRef = useRef<TurnstileWidgetHandle>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [status, setStatus] = useState<"idle" | "sent" | "error">("idle");

  const forgotPassword = useForgotPassword();

  const handleSubmit = async (event: React.FormEvent) => {
    event.preventDefault();
    setStatus("idle");
    setIsSubmitting(true);

    try {
      await forgotPassword.mutateAsync({
        email,
        ...(captchaToken ? { captchaToken } : {}),
      });
      // Neutral confirmation: identical whether the account exists or not,
      // so the page never reveals whether an email is registered.
      setStatus("sent");
      toast("If that email has an account, a password-reset link is on its way.");
    } catch {
      // Rendered from forgotPassword.error below; swallowing here only keeps
      // a rejected promise from becoming an unhandled rejection.
    } finally {
      setIsSubmitting(false);
      captchaRef.current?.reset();
    }
  };

  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <Card className="w-full max-w-md">
        <CardHeader>
          <CardTitle className="text-2xl">Forgot password?</CardTitle>
          <CardDescription>Enter your email and we'll send a password-reset link.</CardDescription>
        </CardHeader>

        <CardContent>
          <FadeIn>
            <form onSubmit={handleSubmit} className="space-y-4">
              <div className="space-y-2">
                <Label htmlFor="forgot-email">Email address</Label>
                <Input
                  id="forgot-email"
                  type="email"
                  required
                  autoComplete="email"
                  placeholder="you@example.com"
                  value={email}
                  onChange={(event) => setEmail(event.target.value)}
                  disabled={isSubmitting}
                />
              </div>

              <TurnstileWidget ref={captchaRef} onToken={setCaptchaToken} />

              <Button
                type="submit"
                className="w-full"
                disabled={isSubmitting || forgotPassword.isPending}
              >
                {isSubmitting || forgotPassword.isPending ? <Mail className="mr-2 size-4" /> : null}
                {status === "sent" ? "Link sent" : "Send reset link"}
              </Button>

              {forgotPassword.error ? (
                <p
                  role="alert"
                  className="form-message animate-in fade-in rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive duration-150"
                >
                  {normalizeAuthError(forgotPassword.error)}
                </p>
              ) : null}

              {status === "sent" ? (
                <p
                  role="status"
                  className="rounded-md bg-muted px-3 py-2 text-sm text-muted-foreground animate-in fade-in"
                >
                  If that email has an account, a password-reset link is on its way. Open the link and set a new password.
                </p>
              ) : null}
            </form>
          </FadeIn>

          <p className="text-center text-sm text-muted-foreground mt-4">
            Remember your password?{" "}
            <Link to="/login" className="font-medium underline underline-offset-4">
              Sign in instead
            </Link>
          </p>
        </CardContent>
      </Card>
    </div>
  );
}
