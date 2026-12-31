type EmailMessage = { from: string; to: string; subject: string; html: string };
type EmailResult = { data: { id: string } | null; error: { message: string; status?: number } | null };

// Use the provider's documented HTTPS API, with no HTML-parsing SDK dependency.
// No configuration or provider response body is ever logged.
export async function sendEmail(
  message: EmailMessage,
  apiKey = process.env.RESEND_API_KEY,
  request: typeof fetch = fetch,
): Promise<EmailResult | null> {
  if (!apiKey || apiKey.startsWith("re_placeholder")) return null;
  try {
    const response = await request("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify(message),
      signal: AbortSignal.timeout(10_000),
      redirect: "error",
    });
    if (!response.ok) {
      return { data: null, error: { message: "Email provider rejected request", status: response.status } };
    }
    const result: unknown = await response.json();
    if (typeof result !== "object" || result === null || !("id" in result) || typeof result.id !== "string") {
      return { data: null, error: { message: "Invalid provider response" } };
    }
    return { data: { id: result.id }, error: null };
  } catch {
    return { data: null, error: { message: "Email provider unavailable" } };
  }
}
