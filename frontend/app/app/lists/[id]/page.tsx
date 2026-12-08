import type { BootstrapResp, ProjectBoardResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { BoardWorkspace } from "@/components/BoardWorkspace";

export const dynamic = "force-dynamic";

export default async function PrivateListPage({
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
        私人清单不存在或暂无访问权限。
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
