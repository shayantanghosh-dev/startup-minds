import { createClient, createAdminClient } from "@/lib/supabase/server";
import { NextRequest, NextResponse } from "next/server";
import { sendEmail } from "@/lib/email/transport";
import { escapeHtml } from "@/lib/security/requests";
import { z } from "zod";

const announcementSchema = z.object({
  title: z.string().trim().min(1).max(160),
  body: z.string().trim().min(1).max(3000),
  audience: z.enum(["all", "founders", "investors", "reviewers"]).default("all"),
  send_email: z.boolean().default(false),
  cta_url: z.url().refine(value => {
    try { return new URL(value).protocol === "https:"; } catch { return false; }
  }).optional(),
});

// POST /api/admin/announcements — create a platform announcement
// Fans out in-app notifications + optional email to targeted audience
export async function POST(req: NextRequest) {
  const supabase = await createClient();
  const adminSupabase = createAdminClient();

  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ error: "Unauthorized" }, { status: 401 });

  const { data: profile } = await supabase.from("users").select("role").eq("id", user.id).single();
  if (!profile || !["sub_admin", "super_admin"].includes(profile.role)) {
    return NextResponse.json({ error: "Forbidden" }, { status: 403 });
  }

  let raw: unknown;
  try {
    const text = await req.text();
    if (Buffer.byteLength(text, "utf8") > 16_384) {
      return NextResponse.json({ error: "Request too large" }, { status: 413 });
    }
    raw = JSON.parse(text);
  } catch {
    return NextResponse.json({ error: "Invalid JSON" }, { status: 400 });
  }
  const parsed = announcementSchema.safeParse(raw);
  if (!parsed.success) {
    return NextResponse.json({ error: "Invalid announcement" }, { status: 400 });
  }
  const { title, body, audience, send_email, cta_url } = parsed.data;

  // Fetch target users
  let usersQuery = adminSupabase.from("users").select("id, email, full_name, role").eq("is_active", true);

  if (audience !== "all") {
    const roleMap: Record<string, string> = {
      founders: "founder",
      investors: "investor",
      reviewers: "reviewer",
    };
    const targetRole = roleMap[audience];
    if (targetRole) usersQuery = usersQuery.eq("role", targetRole);
  }

  const { data: targetUsers } = await usersQuery;
  if (!targetUsers || targetUsers.length === 0) {
    return NextResponse.json({ error: "No users found for audience" }, { status: 404 });
  }

  // Keep optional email sends bounded on the free-tier serverless runtime.
  // Larger announcements may still use in-app notifications.
  if (send_email && targetUsers.length > 10) {
    return NextResponse.json({ error: "Email delivery is limited to 10 recipients per announcement. Use in-app delivery for larger audiences." }, { status: 422 });
  }

  // Batch insert in-app notifications (chunks of 200)
  const notifications = targetUsers.map(u => ({
    user_id: u.id,
    type: "admin_announcement" as const,
    title,
    body,
    data: {
      audience,
      sent_by: user.id,
      ...(cta_url ? { cta_url } : {}),
    },
    is_read: false,
  }));

  const CHUNK = 200;
  let inserted = 0;
  for (let i = 0; i < notifications.length; i += CHUNK) {
    const { error } = await adminSupabase
      .from("notifications")
      .insert(notifications.slice(i, i + CHUNK));
    if (!error) inserted += Math.min(CHUNK, notifications.length - i);
  }

  // Optional email delivery
  let emailsSent = 0;
  if (send_email && process.env.RESEND_API_KEY && !process.env.RESEND_API_KEY.startsWith("re_placeholder")) {
    const fromEmail = process.env.RESEND_FROM_EMAIL ?? "noreply@startupminds.in";

    // Send at a conservative pace and count only confirmed provider responses.
    for (const [index, u] of targetUsers.entries()) {
      if (index > 0) await new Promise(resolve => setTimeout(resolve, 600));
      const result = await sendEmail({
            from: `StartupMinds <${fromEmail}>`,
            to: u.email,
            subject: `[StartupMinds] ${title}`,
            html: `
              <div style="font-family:sans-serif;max-width:600px;margin:0 auto">
                <h2 style="color:#6366f1">${escapeHtml(title)}</h2>
                <p style="color:#374151;line-height:1.6">${escapeHtml(body)}</p>
                ${cta_url ? `<a href="${escapeHtml(cta_url)}" style="display:inline-block;margin-top:16px;padding:10px 20px;background:#6366f1;color:white;border-radius:6px;text-decoration:none">View Now</a>` : ""}
                <hr style="margin:24px 0;border-color:#e5e7eb"/>
                <p style="font-size:12px;color:#9ca3af">
                  You received this because you are a member of StartupMinds.
                  <a href="${process.env.NEXT_PUBLIC_APP_URL ?? "https://startupminds.in"}/dashboard/${u.role}/settings">Manage notifications</a>
                </p>
              </div>
            `,
          });
      if (result && !result.error) emailsSent++;
    }
  }

  // Audit log
  await supabase.from("audit_logs").insert({
    actor_id: user.id,
    action: "admin_announcement_sent",
    entity_type: "platform",
    entity_id: null,
    new_data: { title, audience, recipients: inserted, emails_sent: emailsSent },
  });

  return NextResponse.json({
    success: true,
    notifications_sent: inserted,
    emails_sent: emailsSent,
    audience,
  });
}
