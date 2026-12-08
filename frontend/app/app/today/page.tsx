import type { BootstrapResp, TodayViewResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { FocusViewClient } from "@/components/FocusViewClient";

export const dynamic = "force-dynamic";

export default async function TodayPage() {
  const [bootRes, todayRes] = await Promise.all([
    ssrFetchJson<BootstrapResp>("/bootstrap"),
    ssrFetchJson<TodayViewResp>("/views/today"),
  ]);
  if (!bootRes.ok || !bootRes.data || !todayRes.ok || !todayRes.data) {
    return (
      <div className="p-6 text-sm text-muted-foreground">
        无法加载「今日聚焦」数据，请刷新重试。
      </div>
    );
  }
  return (
    <FocusViewClient
      currentUserId={bootRes.data.user.id}
      initial={{
        kind: "today",
        data: todayRes.data,
        inboxProjectId: bootRes.data.inbox_project_id,
      }}
    />
  );
}
