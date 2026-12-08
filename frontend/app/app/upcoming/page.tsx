import type { BootstrapResp, UpcomingViewResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { FocusViewClient } from "@/components/FocusViewClient";

export const dynamic = "force-dynamic";

export default async function UpcomingPage() {
  const [bootRes, upRes] = await Promise.all([
    ssrFetchJson<BootstrapResp>("/bootstrap"),
    ssrFetchJson<UpcomingViewResp>("/views/upcoming?days=7"),
  ]);
  if (!bootRes.ok || !bootRes.data || !upRes.ok || !upRes.data) {
    return (
      <div className="p-6 text-sm text-muted-foreground">
        无法加载「未来 7 天」日程数据，请刷新重试。
      </div>
    );
  }
  return (
    <FocusViewClient
      currentUserId={bootRes.data.user.id}
      initial={{
        kind: "upcoming",
        data: upRes.data,
        inboxProjectId: bootRes.data.inbox_project_id,
      }}
    />
  );
}
