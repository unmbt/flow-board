"use client";

import * as React from "react";
import { useCallback, useEffect, useState } from "react";
import { Loader2, RotateCcw, Trash2 } from "lucide-react";
import type { TrashListResp } from "@/lib/api.client";
import { apiFetch } from "@/lib/http";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";

export function TrashModal({
  open,
  projectId,
  onClose,
  onRestored,
}: {
  open: boolean;
  projectId: string | null;
  onClose: () => void;
  onRestored: () => void;
}) {
  const [trash, setTrash] = useState<TrashListResp | null>(null);
  const [loading, setLoading] = useState(false);

  const load = useCallback(async () => {
    if (!projectId) return;
    setLoading(true);
    const res = await apiFetch<TrashListResp>(
      `/api/v1/projects/${projectId}/trash`,
    );
    setLoading(false);
    if (res.ok && res.data) {
      setTrash(res.data);
    }
  }, [projectId]);

  useEffect(() => {
    if (open && projectId) {
      void load();
    }
  }, [open, projectId, load]);

  return (
    <Dialog open={open} onOpenChange={(v) => !v && onClose()}>
      <DialogContent className="max-h-[80vh] overflow-y-auto sm:max-w-lg">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <Trash2 className="size-4" />
            30 天回收站
          </DialogTitle>
          <DialogDescription>
            软删除的任务与项目将在回收站保留 30 天，到期后由系统维护任务自动物理清理
          </DialogDescription>
        </DialogHeader>

        {loading && !trash ? (
          <div className="flex items-center justify-center py-8 text-xs text-muted-foreground">
            <Loader2 className="mr-2 size-4 animate-spin" />
            加载中…
          </div>
        ) : trash ? (
          <div className="space-y-4">
            <div className="space-y-1.5">
              <div className="text-xs font-semibold">
                当前项目已删任务 ({trash.tasks.length})
              </div>
              {trash.tasks.length === 0 ? (
                <p className="text-xs text-muted-foreground py-2">
                  当前项目回收站暂无任务
                </p>
              ) : (
                trash.tasks.map((t) => (
                  <div
                    key={t.id}
                    className="flex items-center justify-between rounded-md border px-3 py-2 text-xs"
                  >
                    <div className="min-w-0">
                      <div className="font-medium truncate">{t.title}</div>
                      <div className="text-[11px] text-muted-foreground">
                        删除人：{t.deleted_by_name || "未知"} ·{" "}
                        {new Date(Number(t.deleted_at_ms)).toLocaleString()}
                      </div>
                    </div>
                    <Button
                      size="sm"
                      variant="outline"
                      className="h-7 text-xs shrink-0"
                      onClick={async () => {
                        const r = await apiFetch(`/api/v1/tasks/${t.id}/restore`, {
                          method: "POST",
                        });
                        if (r.ok) {
                          await load();
                          onRestored();
                        }
                      }}
                    >
                      <RotateCcw className="mr-1 size-3" />
                      恢复
                    </Button>
                  </div>
                ))
              )}
            </div>

            {trash.deleted_projects.length > 0 && (
              <div className="space-y-1.5">
                <div className="text-xs font-semibold">
                  我拥有的已删除项目 ({trash.deleted_projects.length})
                </div>
                {trash.deleted_projects.map((p) => (
                  <div
                    key={p.id}
                    className="flex items-center justify-between rounded-md border px-3 py-2 text-xs"
                  >
                    <div className="flex items-center gap-2">
                      <span
                        className="size-2.5 rounded-full"
                        style={{ backgroundColor: p.color }}
                      />
                      <span className="font-medium">{p.name}</span>
                    </div>
                    <Button
                      size="sm"
                      variant="outline"
                      className="h-7 text-xs"
                      onClick={async () => {
                        const r = await apiFetch(
                          `/api/v1/projects/${p.id}/restore`,
                          { method: "POST" },
                        );
                        if (r.ok) {
                          window.location.href = `/app/projects/${p.id}`;
                        }
                      }}
                    >
                      <RotateCcw className="mr-1 size-3" />
                      恢复项目
                    </Button>
                  </div>
                ))}
              </div>
            )}
          </div>
        ) : null}
      </DialogContent>
    </Dialog>
  );
}
