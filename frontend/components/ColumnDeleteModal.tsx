"use client";

import * as React from "react";
import { useState } from "react";
import { AlertTriangle, Loader2 } from "lucide-react";
import type { ColumnDto } from "@/lib/api.client";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { NativeSelect } from "@/components/ui/select";

export function ColumnDeleteModal({
  open,
  column,
  otherColumns,
  taskCount,
  onClose,
  onConfirmMigrate,
}: {
  open: boolean;
  column: ColumnDto | null;
  otherColumns: ColumnDto[];
  taskCount: number;
  onClose: () => void;
  onConfirmMigrate: (targetColumnId: string) => Promise<void>;
}) {
  const [targetId, setTargetId] = useState(otherColumns[0]?.id ?? "");
  const [busy, setBusy] = useState(false);

  const effectiveTarget =
    targetId && otherColumns.some((c) => c.id === targetId)
      ? targetId
      : (otherColumns[0]?.id ?? "");

  return (
    <Dialog open={open} onOpenChange={(v) => !v && onClose()}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <AlertTriangle className="size-5 text-amber-500" />
            迁移分栏内的任务后删除
          </DialogTitle>
          <DialogDescription>
            分栏「{column?.name}」中仍有 {taskCount} 个活动任务。请选择将这些任务迁移至哪一目标分栏，系统将在同一事务内完成迁移与删栏。
          </DialogDescription>
        </DialogHeader>

        <div className="space-y-2 py-2">
          <label className="text-xs font-medium text-foreground">目标分栏</label>
          <NativeSelect
            value={effectiveTarget}
            onChange={(e) => setTargetId(e.target.value)}
            className="w-full text-xs"
          >
            {otherColumns.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </NativeSelect>
        </div>

        <DialogFooter>
          <Button variant="outline" onClick={onClose} disabled={busy}>
            取消
          </Button>
          <Button
            variant="destructive"
            disabled={busy || !effectiveTarget}
            onClick={async () => {
              if (!effectiveTarget) return;
              setBusy(true);
              await onConfirmMigrate(effectiveTarget);
              setBusy(false);
            }}
          >
            {busy && <Loader2 className="mr-2 size-4 animate-spin" />}
            迁移任务并删除分栏
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
