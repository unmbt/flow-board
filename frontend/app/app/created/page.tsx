import type { BootstrapResp, CreatedByMeResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { FocusViewClient } from "@/components/FocusViewClient";

export const dynamic = "force-dynamic";

export default async function CreatedByMePage() {
  const [bootRes, crRes] = await Promise.all([
    ssrFetchJson<BootstrapResp>("/bootstrap"),
    ssrFetchJson<CreatedByMeResp>("/views/created-by-me"),
  ]);
  if (!bootRes.ok || !bootRes.data || !crRes.ok || !crRes.data) {
    return (
      <div className="p-6 text-sm text-muted-foreground">
        无法加载「我创建的」任务数据，请刷新重试。
      </div>
    );
  }
  return (
    <FocusViewClient
      currentUserId={bootRes.data.user.id}
      initial={{
        kind: "created",
        data: crRes.data,
        inboxProjectId: bootRes.data.inbox_project_id,
      }}
    />
  );
}
