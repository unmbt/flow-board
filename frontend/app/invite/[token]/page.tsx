import type { BootstrapResp, InvitePreviewResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { InviteAcceptCard } from "@/components/InviteAcceptCard";

export const dynamic = "force-dynamic";

export default async function InvitePage({
  params,
}: {
  params: Promise<{ token: string }>;
}) {
  const { token } = await params;
  const [previewRes, bootRes] = await Promise.all([
    ssrFetchJson<InvitePreviewResp>(`/invites/${encodeURIComponent(token)}/preview`),
    ssrFetchJson<BootstrapResp>("/bootstrap"),
  ]);

  return (
    <main className="flex min-h-screen items-center justify-center bg-gradient-to-br from-indigo-50/70 via-slate-50 to-slate-100 p-6">
      <InviteAcceptCard
        token={token}
        preview={previewRes.ok && previewRes.data ? previewRes.data : null}
        isAuthenticated={bootRes.ok && Boolean(bootRes.data)}
      />
    </main>
  );
}
