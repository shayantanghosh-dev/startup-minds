"use client";

import { useState } from "react";
import { useForm } from "react-hook-form";
import { zodResolver } from "@hookform/resolvers/zod";
import { z } from "zod";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Eye, EyeOff, Loader2, Zap, Search, CheckCircle2 } from "lucide-react";
import { Separator } from "@/components/ui/separator";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { createClient } from "@/lib/supabase/client";

const schema = z.object({
  full_name: z.string().min(2, "Name must be at least 2 characters"),
  email: z.string().email("Invalid email address"),
  password: z
    .string()
    .min(8, "Password must be at least 8 characters")
    .regex(/[A-Z]/, "Must contain uppercase letter")
    .regex(/[0-9]/, "Must contain a number"),
  role: z.enum(["founder", "investor"]),
});

type FormData = z.infer<typeof schema>;

const ROLE_BENEFITS: Record<string, { perks: string[]; icon: React.ElementType; color: string }> = {
  founder: {
    icon: Zap,
    color: "border-blue-500 bg-blue-50 dark:bg-blue-950/30",
    perks: [
      "AI-powered pitch analysis",
      "Investor matching algorithm",
      "Expert reviewer feedback",
      "Startup Health Score™",
    ],
  },
  investor: {
    icon: Search,
    color: "border-purple-500 bg-purple-50 dark:bg-purple-950/30",
    perks: [
      "Curated, pre-screened deal flow",
      "AI compatibility matching",
      "Private deal rooms & CRM",
      "Verification workflow",
    ],
  },
};

export function RegisterForm() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const defaultRole = searchParams.get("role") === "investor" ? "investor" : "founder";
  const [showPassword, setShowPassword] = useState(false);
  const supabase = createClient();

  const {
    register,
    handleSubmit,
    watch,
    formState: { errors, isSubmitting },
  } = useForm<FormData>({
    resolver: zodResolver(schema),
    defaultValues: { role: defaultRole },
  });

  const role = watch("role");
  const roleInfo = ROLE_BENEFITS[role];

  async function signInWithGoogle() {
    const { error } = await supabase.auth.signInWithOAuth({
      provider: "google",
      options: { redirectTo: `${window.location.origin}/api/auth/callback` },
    });
    if (error) toast.error(error.message);
  }

  async function signInWithLinkedIn() {
    const { error } = await supabase.auth.signInWithOAuth({
      provider: "linkedin_oidc",
      options: { redirectTo: `${window.location.origin}/api/auth/callback` },
    });
    if (error) toast.error(error.message);
  }

  async function onSubmit(data: FormData) {
    const { data: authData, error } = await supabase.auth.signUp({
      email: data.email,
      password: data.password,
      options: {
        data: { full_name: data.full_name, role: data.role },
        emailRedirectTo: `${window.location.origin}/api/auth/callback`,
      },
    });

    if (error) { toast.error(error.message); return; }

    if (authData.session) {
      toast.success("Account created.");
      router.push(`/dashboard/${data.role}`);
      router.refresh();
    } else if (authData.user) {
      toast.success("Check your email for your confirmation link before signing in.");
      router.push("/login");
    }
  }

  return (
    <div className="space-y-5">
      <div>
        <h2 className="text-2xl font-bold tracking-tight">Create your account</h2>
        <p className="text-muted-foreground mt-1 text-sm">
          Explore StartupMinds using disposable demonstration information
        </p>
      </div>

      {/* OAuth */}
      <div className="grid grid-cols-2 gap-3">
        <Button type="button" variant="outline" className="w-full h-10" onClick={signInWithGoogle}>
          <svg className="mr-2 h-4 w-4" viewBox="0 0 24 24">
            <path d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" fill="#4285F4" />
            <path d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" fill="#34A853" />
            <path d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z" fill="#FBBC05" />
            <path d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z" fill="#EA4335" />
          </svg>
          Google
        </Button>
        <Button type="button" variant="outline" className="w-full h-10" onClick={signInWithLinkedIn}>
          <svg className="mr-2 h-4 w-4" viewBox="0 0 24 24" fill="#0A66C2">
            <path d="M20.447 20.452h-3.554v-5.569c0-1.328-.027-3.037-1.852-3.037-1.853 0-2.136 1.445-2.136 2.939v5.667H9.351V9h3.414v1.561h.046c.477-.9 1.637-1.85 3.37-1.85 3.601 0 4.267 2.37 4.267 5.455v6.286zM5.337 7.433a2.062 2.062 0 01-2.063-2.065 2.064 2.064 0 112.063 2.065zm1.782 13.019H3.555V9h3.564v11.452zM22.225 0H1.771C.792 0 0 .774 0 1.729v20.542C0 23.227.792 24 1.771 24h20.451C23.2 24 24 23.227 24 22.271V1.729C24 .774 23.2 0 22.222 0h.003z" />
          </svg>
          LinkedIn
        </Button>
      </div>

      <div className="relative">
        <Separator />
        <span className="absolute inset-0 flex items-center justify-center">
          <span className="bg-background px-2 text-xs text-muted-foreground">or register with email</span>
        </span>
      </div>

      <form onSubmit={handleSubmit(onSubmit)} className="space-y-4">
        {/* Role selection */}
        <div className="space-y-2">
          <fieldset className="space-y-2">
            <legend className="text-sm font-medium">I want to...</legend>
            <div className="grid grid-cols-2 gap-3">
            {[
              { value: "founder", label: "Raise Funding", sublabel: "I have a startup" },
              { value: "investor", label: "Invest", sublabel: "I look for deals" },
            ].map((option) => (
              <div key={option.value}>
                <input type="radio" value={option.value} id={option.value} className="peer sr-only" {...register("role")} />
                <Label
                  htmlFor={option.value}
                  className={`flex flex-col cursor-pointer rounded-xl border-2 p-3.5 transition-all peer-focus-visible:ring-2 peer-focus-visible:ring-ring peer-focus-visible:ring-offset-2 ${
                    role === option.value
                      ? "border-primary bg-primary/5 shadow-sm"
                      : "border-border hover:border-primary/40"
                  }`}
                >
                  <span className="font-semibold text-sm">{option.label}</span>
                  <span className="text-muted-foreground text-xs mt-0.5">{option.sublabel}</span>
                </Label>
              </div>
            ))}
            </div>
          </fieldset>

          {/* Role perks */}
          <div className={`rounded-xl border-2 p-3 transition-all ${roleInfo.color}`}>
            <p className="text-xs font-semibold mb-2 text-foreground">What you&apos;ll get:</p>
            <div className="space-y-1">
              {roleInfo.perks.map((perk) => (
                <div key={perk} className="flex items-center gap-2 text-xs text-muted-foreground">
                  <CheckCircle2 className="h-3 w-3 text-primary shrink-0" />
                  {perk}
                </div>
              ))}
            </div>
          </div>
        </div>

        <div className="space-y-2">
          <Label htmlFor="full_name" className="text-sm">Full Name</Label>
          <Input id="full_name" placeholder="Your full name" autoComplete="name" aria-invalid={!!errors.full_name} aria-describedby={errors.full_name ? "full_name-error" : undefined} {...register("full_name")} />
          {errors.full_name && <p id="full_name-error" role="alert" className="text-destructive text-xs">{errors.full_name.message}</p>}
        </div>

        <div className="space-y-2">
          <Label htmlFor="email" className="text-sm">Email Address</Label>
          <Input id="email" type="email" placeholder="you@example.com" autoComplete="email" aria-invalid={!!errors.email} aria-describedby={errors.email ? "email-error" : undefined} {...register("email")} />
          {errors.email && <p id="email-error" role="alert" className="text-destructive text-xs">{errors.email.message}</p>}
        </div>

        <div className="space-y-2">
          <Label htmlFor="password" className="text-sm">Password</Label>
          <div className="relative">
            <Input
              id="password"
              type={showPassword ? "text" : "password"}
              placeholder="Min 8 chars, 1 uppercase, 1 number"
              autoComplete="new-password"
              aria-invalid={!!errors.password} aria-describedby={errors.password ? "password-error" : undefined} {...register("password")}
            />
            <button
              type="button"
              aria-label={showPassword ? "Hide password" : "Show password"}
              onClick={() => setShowPassword(!showPassword)}
              className="absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground"
            >
              {showPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
            </button>
          </div>
          {errors.password && <p id="password-error" role="alert" className="text-destructive text-xs">{errors.password.message}</p>}
        </div>

        <Button type="submit" className="w-full h-11 font-semibold" disabled={isSubmitting}>
          {isSubmitting ? (
            <><Loader2 className="mr-2 h-4 w-4 animate-spin" /> Creating account…</>
          ) : (
            <>Create Free Account</>
          )}
        </Button>
      </form>

      <p className="text-center text-sm text-muted-foreground">
        Already have an account?{" "}
        <Link href="/login" className="text-primary font-semibold hover:underline">Sign in</Link>
      </p>

      <p className="text-center text-[11px] text-muted-foreground">
        Portfolio demonstration only. Do not submit genuine KYC documents, investment information or confidential pitches.
      </p>
    </div>
  );
}
