import type { BootstrapResp, InboxViewResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { FocusViewClient } from "@/components/FocusViewClient";

export const dynamic = "force-dynamic";

export default async function InboxPage() {
  const [bootRes, inboxRes] = await Promise.all([
    ssrFetchJson<BootstrapResp>("/bootstrap"),
    ssrFetchJson<InboxViewResp>("/views/inbox"),
  ]);
  if (!bootRes.ok || !bootRes.data || !inboxRes.ok || !inboxRes.data) {
    return (
      <div className="p-6 text-sm text-muted-foreground">
        无法加载「收集箱」数据，请刷新重试。
      </div>
    );
  }
  return (
    <FocusViewClient
      currentUserId={bootRes.data.user.id}
      initial={{
        kind: "inbox",
        data: inboxRes.data,
      }}
    />
  );
}
