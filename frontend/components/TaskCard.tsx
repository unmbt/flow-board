"use client";

import * as React from "react";
import { Calendar, CheckSquare, FileText } from "lucide-react";
import type { TaskCardDto } from "@/lib/api.client";
import { UserAvatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Checkbox } from "@/components/ui/checkbox";
import { cn } from "@/lib/utils";

const PRIORITY_STRIPE: Record<number, string> = {
  1: "border-l-4 border-l-rose-500",
  2: "border-l-4 border-l-amber-500",
  3: "border-l-4 border-l-sky-400/70",
  4: "border-l-4 border-l-slate-200",
};

function formatDueChip(dueAtMs: string | null, isCompleted: boolean): {
  text: string;
  overdue: boolean;
} | null {
  if (!dueAtMs) return null;
  const ts = Number(dueAtMs);
  if (!Number.isFinite(ts) || ts <= 0) return null;
  const d = new Date(ts);
  const now = new Date();
  const todayStart = new Date(
    now.getFullYear(),
    now.getMonth(),
    now.getDate(),
  ).getTime();
  const tomorrowStart = todayStart + 86400_000;
  const afterTomorrowStart = tomorrowStart + 86400_000;
  const overdue = !isCompleted && ts < Date.now();

  let label: string;
  if (ts >= todayStart && ts < tomorrowStart) {
    label = "今天";
  } else if (ts >= tomorrowStart && ts < afterTomorrowStart) {
    label = "明天";
  } else {
    label = `${d.getMonth() + 1}/${d.getDate()}`;
  }
  return { text: label, overdue };
}

export interface TaskCardProps {
  task: TaskCardDto;
  selected?: boolean;
  isActiveDetail?: boolean;
  completing?: boolean;
  draggable?: boolean;
  canEdit?: boolean;
  showProjectBadge?: boolean;
  presenceHolderName?: string;
  onOpen: (task: TaskCardDto) => void;
  onShiftToggleSelect?: (taskId: string) => void;
  onToggleComplete: (task: TaskCardDto) => void;
  onQuickAction?: (
    task: TaskCardDto,
    action: "assign_me" | "due_today" | "cycle_priority",
  ) => void;
  onDragStart?: (e: React.DragEvent<HTMLDivElement>, task: TaskCardDto) => void;
  onDragOverCard?: (
    e: React.DragEvent<HTMLDivElement>,
    task: TaskCardDto,
  ) => void;
}

export function TaskCard({
  task,
  selected = false,
  isActiveDetail = false,
  completing = false,
  draggable = true,
  canEdit = true,
  showProjectBadge = false,
  presenceHolderName,
  onOpen,
  onShiftToggleSelect,
  onToggleComplete,
  onQuickAction,
  onDragStart,
  onDragOverCard,
}: TaskCardProps) {
  const isCompleted = Boolean(task.completed_at_ms);
  const due = formatDueChip(task.due_at_ms, isCompleted);
  const hasFooterMeta =
    Boolean(due) ||
    task.subtask_total > 0 ||
    task.assignees.length > 0 ||
    task.tags.length > 0 ||
    showProjectBadge ||
    task.has_description;

  function handleKeyDown(e: React.KeyboardEvent<HTMLDivElement>) {
    if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) {
      return;
    }
    if (e.key === " " && canEdit) {
      e.preventDefault();
      onToggleComplete(task);
    } else if ((e.key === "e" || e.key === "E" || e.key === "Enter")) {
      e.preventDefault();
      onOpen(task);
    } else if ((e.key === "m" || e.key === "M") && canEdit && onQuickAction) {
      e.preventDefault();
      onQuickAction(task, "assign_me");
    } else if ((e.key === "d" || e.key === "D") && canEdit && onQuickAction) {
      e.preventDefault();
      onQuickAction(task, "due_today");
    } else if ((e.key === "p" || e.key === "P") && canEdit && onQuickAction) {
      e.preventDefault();
      onQuickAction(task, "cycle_priority");
    }
  }

  return (
    <div
      tabIndex={0}
      role="button"
      data-task-id={task.id}
      draggable={draggable && canEdit}
      onDragStart={(e) => onDragStart?.(e, task)}
      onDragOver={(e) => onDragOverCard?.(e, task)}
      onKeyDown={handleKeyDown}
      onClick={(e) => {
        if (e.shiftKey && onShiftToggleSelect) {
          e.preventDefault();
          onShiftToggleSelect(task.id);
          return;
        }
        onOpen(task);
      }}
      className={cn(
        "group relative rounded-lg border bg-card px-3 py-2.5 shadow-xs transition-all duration-300 outline-none select-none cursor-pointer hover:border-primary/40 hover:shadow-sm focus-visible:ring-2 focus-visible:ring-primary/50",
        PRIORITY_STRIPE[task.priority] ?? PRIORITY_STRIPE[3],
        selected && "ring-2 ring-primary bg-primary/5",
        isActiveDetail && "border-primary shadow-md",
        (isCompleted || completing) && "opacity-60",
      )}
    >
      {/* Element 1: Checkbox + Title */}
      <div className="flex items-start gap-2">
        <div
          className="pt-0.5"
          onClick={(e) => {
            e.stopPropagation();
          }}
        >
          <Checkbox
            checked={isCompleted || completing}
            disabled={!canEdit}
            aria-label={`完成 ${task.title}`}
            onCheckedChange={() => onToggleComplete(task)}
          />
        </div>
        <span
          className={cn(
            "flex-1 text-sm leading-snug font-medium text-foreground break-words transition-all duration-500",
            (isCompleted || completing) && "line-through text-muted-foreground",
          )}
        >
          {task.title}
        </span>
        {presenceHolderName && (
          <span
            className="inline-flex shrink-0 items-center gap-1 rounded-full bg-amber-100 px-1.5 py-0.5 text-[10px] font-medium text-amber-800"
            title={`${presenceHolderName} 正在查看/编辑`}
          >
            <span className="size-1.5 rounded-full bg-amber-500 animate-pulse" />
            {presenceHolderName}
          </span>
        )}
      </div>

      {/* Elements 2-4 (strictly empty-hidden when unset) */}
      {hasFooterMeta && (
        <div className="mt-2 flex flex-wrap items-center justify-between gap-1.5 pl-6 text-[11px] text-muted-foreground">
          <div className="flex flex-wrap items-center gap-1.5">
            {showProjectBadge && (
              <span className="inline-flex items-center gap-1 rounded bg-muted px-1.5 py-0.5 text-[10px] font-medium">
                <span
                  className="size-1.5 rounded-full"
                  style={{ backgroundColor: task.project_color }}
                />
                {task.project_name}
              </span>
            )}
            {due && (
              <span
                className={cn(
                  "inline-flex items-center gap-1 rounded px-1.5 py-0.5 font-medium",
                  due.overdue
                    ? "bg-rose-50 text-rose-600"
                    : "bg-slate-100 text-slate-600",
                )}
              >
                <Calendar className="size-3" />
                {due.text}
              </span>
            )}
            {task.subtask_total > 0 && (
              <span className="inline-flex items-center gap-1 rounded bg-slate-100 px-1.5 py-0.5 text-slate-600">
                <CheckSquare className="size-3" />
                {task.subtask_done}/{task.subtask_total}
              </span>
            )}
            {task.has_description && (
              <FileText className="size-3 text-slate-400" aria-label="包含详细描述" />
            )}
            {task.tags.slice(0, 2).map((tg) => (
              <Badge
                key={tg.id}
                variant="outline"
                className="px-1.5 py-0 text-[10px] font-normal"
                style={{
                  borderColor: `${tg.color}55`,
                  color: tg.color,
                  backgroundColor: `${tg.color}12`,
                }}
              >
                {tg.name}
              </Badge>
            ))}
          </div>

          {task.assignees.length > 0 && (
            <div className="flex -space-x-1.5">
              {task.assignees.slice(0, 3).map((a) => (
                <UserAvatar
                  key={a.id}
                  name={a.display_name}
                  color={a.avatar_color}
                  size="sm"
                  className="ring-2 ring-card"
                />
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
