import { createAdminClient, createClient } from "@/lib/supabase/server";
import { analyzePitch, generateStartupHealthScore } from "@/lib/ai/gemini";
import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";
import { extractPitchId } from "@/lib/security/requests";
import { randomUUID } from "node:crypto";

export async function POST(request: NextRequest) {
  const requestId = randomUUID();
  const reply = (body: Record<string, unknown>, status = 200) => NextResponse.json(body, {
    status,
    headers: { "X-Request-ID": requestId, "Cache-Control": "no-store" },
  });
  try {
    const session = await createClient();
    const { data: { user } } = await session.auth.getUser();
    if (!user) return reply({ error: "Unauthorized" }, 401);
    const { data: profile } = await session.from("users").select("role,is_active").eq("id", user.id).maybeSingle();
    if (!profile || profile.role !== "founder" || !profile.is_active) return reply({ error: "Forbidden" }, 403);

    const size = Number(request.headers.get("content-length") ?? 0);
    if (size > 4096) return reply({ error: "Request too large" }, 413);
    const raw = await request.text();
    if (raw.length > 4096) return reply({ error: "Request too large" }, 413);
    let body: unknown;
    try { body = JSON.parse(raw); }
    catch { return reply({ error: "Invalid JSON" }, 400); }
    const pitchId = extractPitchId(body);
    if (!pitchId) return reply({ error: "A valid pitch ID is required" }, 400);

    const { data: visiblePitch } = await session.from("pitches").select("id,startup_id").eq("id", pitchId).maybeSingle();
    if (!visiblePitch) return reply({ error: "Pitch not found" }, 404);
    const { data: ownedStartup } = await session.from("startups").select("id").eq("id", visiblePitch.startup_id).eq("founder_id", user.id).maybeSingle();
    if (!ownedStartup) return reply({ error: "Pitch not found" }, 404);

    if (!process.env.GROQ_API_KEY) return reply({ error: "Analysis is currently unavailable" }, 503);
    const { data: allowed, error: limitError } = await session.rpc("claim_pitch_analysis_rate_limit");
    if (limitError) {
      console.error("pitch_analysis rate limiter unavailable", { requestId, code: limitError.code });
      return reply({ error: "Analysis is currently unavailable" }, 503);
    }
    if (!allowed) return NextResponse.json({ error: "Analysis limit reached. Try again in five minutes." }, { status: 429, headers: { "Retry-After": "300", "X-Request-ID": requestId, "Cache-Control": "no-store" } });
    const supabase = createAdminClient();

    // Get pitch data
    const { data: pitch, error: pitchError } = await supabase
      .from("pitches")
      .select("*, startups(*)")
      .eq("id", pitchId)
      .eq("startup_id", ownedStartup.id)
      .single();

    if (pitchError || !pitch) {
      return reply({ error: "Pitch not found" }, 404);
    }

    // Run AI pitch analysis (required — fail fast if this errors)
    let aiAnalysis;
    try {
      aiAnalysis = await analyzePitch(pitch);
    } catch {
      console.error("pitch_analysis provider failed", { requestId });
      return reply({ error: "AI analysis failed. Try again later." }, 502);
    }

    // Save AI analysis to pitch
    const { error: updateError } = await supabase
      .from("pitches")
      .update({
        ai_quality_score: aiAnalysis.quality_score,
        ai_analysis: aiAnalysis,
      })
      .eq("id", pitchId)
      .eq("startup_id", ownedStartup.id);

    if (updateError) {
      console.error("pitch_analysis persistence failed", { requestId, code: updateError.code });
      return reply({ error: "Analysis could not be saved" }, 500);
    }

    // Health score generation is non-fatal — don't let it crash the whole request
    let healthScoreUpdated = false;
    try {
      const healthScoreData = await generateStartupHealthScore({
        startup: pitch.startups,
        pitch,
      });

      const { error: scoreError } = await supabase.from("startup_health_scores").upsert({
        startup_id: pitch.startup_id,
        ...healthScoreData,
        computed_at: new Date().toISOString(),
      }, { onConflict: "startup_id" });
      if (scoreError) throw scoreError;

      const { error: startupError } = await supabase
        .from("startups")
        .update({ health_score: healthScoreData.overall_score })
        .eq("id", pitch.startup_id);
      if (startupError) throw startupError;
      healthScoreUpdated = true;
    } catch {
      console.error("pitch_analysis health score failed", { requestId });
    }

    // Audit log (non-fatal)
    try {
      await supabase.from("audit_logs").insert({
        actor_id: user.id,
        action: "pitch_ai_analyzed",
        entity_type: "pitch",
        entity_id: pitchId,
        new_data: { quality_score: aiAnalysis.quality_score },
      });
    } catch {
      // ignore audit log failures
    }

    return reply({ success: true, quality_score: aiAnalysis.quality_score, health_score_updated: healthScoreUpdated });
  } catch {
    console.error("pitch_analysis request failed", { requestId });
    return reply({ error: "Analysis failed" }, 500);
  }
}
