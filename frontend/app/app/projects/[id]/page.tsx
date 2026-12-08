import type { BootstrapResp, ProjectBoardResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { BoardWorkspace } from "@/components/BoardWorkspace";

export const dynamic = "force-dynamic";

export default async function SharedProjectPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const [bootRes, boardRes] = await Promise.all([
    ssrFetchJson<BootstrapResp>("/bootstrap"),
    ssrFetchJson<ProjectBoardResp>(`/projects/${encodeURIComponent(id)}/board`),
  ]);
  if (!bootRes.ok || !bootRes.data || !boardRes.ok || !boardRes.data) {
    return (
      <div className="p-6 text-sm text-muted-foreground">
        团队项目不存在或你尚未获得访问权限。
      </div>
    );
  }
  return (
    <BoardWorkspace
      initialBoard={boardRes.data}
      currentUserId={bootRes.data.user.id}
    />
  );
}
