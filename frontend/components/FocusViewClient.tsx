"use client";

import * as React from "react";
import { useState } from "react";
import { AlertCircle, CalendarDays, Inbox, Sun, UserCheck } from "lucide-react";
import type {
  CreatedByMeResp,
  InboxViewResp,
  TaskCardDto,
  TodayViewResp,
  UpcomingViewResp,
} from "@/lib/api.client";
import { apiFetch } from "@/lib/http";
import type { QuickParseResult } from "@/lib/quick-parse";
import { Badge } from "@/components/ui/badge";
import { InlineTaskCreator } from "@/components/InlineTaskCreator";
import { TaskCard } from "@/components/TaskCard";
import { TaskDetailDrawer } from "@/components/TaskDetailDrawer";

type FocusMode =
  | { kind: "today"; data: TodayViewResp; inboxProjectId: string }
  | { kind: "inbox"; data: InboxViewResp }
  | { kind: "upcoming"; data: UpcomingViewResp; inboxProjectId: string }
  | { kind: "created"; data: CreatedByMeResp; inboxProjectId: string };

export function FocusViewClient({
  initial,
  currentUserId,
}: {
  initial: FocusMode;
  currentUserId: string;
}) {
  const [state, setState] = useState<FocusMode>(initial);
  const [activeTaskId, setActiveTaskId] = useState<string | null>(null);
  const [projectFilter, setProjectFilter] = useState<string>("all");

  function updateCardEverywhere(updated: TaskCardDto) {
    setState((prev) => {
      if (prev.kind === "today") {
        return {
          ...prev,
          data: {
            ...prev.data,
            overdue_tasks: prev.data.overdue_tasks.map((t) =>
              t.id === updated.id ? updated : t,
            ),
            today_due_tasks: prev.data.today_due_tasks.map((t) =>
              t.id === updated.id ? updated : t,
            ),
            planned_today_tasks: prev.data.planned_today_tasks.map((t) =>
              t.id === updated.id ? updated : t,
            ),
          },
        };
      }
      if (prev.kind === "inbox") {
        return {
          ...prev,
          data: {
            ...prev.data,
            tasks: prev.data.tasks.map((t) =>
              t.id === updated.id ? updated : t,
            ),
          },
        };
      }
      if (prev.kind === "upcoming") {
        return {
          ...prev,
          data: {
            ...prev.data,
            groups: prev.data.groups.map((g) => ({
              ...g,
              tasks: g.tasks.map((t) => (t.id === updated.id ? updated : t)),
            })),
            later_tasks: prev.data.later_tasks.map((t) =>
              t.id === updated.id ? updated : t,
            ),
          },
        };
      }
      return {
        ...prev,
        data: {
          tasks: prev.data.tasks.map((t) =>
            t.id === updated.id ? updated : t,
          ),
        },
      };
    });
  }

  function removeTaskEverywhere(taskId: string) {
    setState((prev) => {
      if (prev.kind === "today") {
        return {
          ...prev,
          data: {
            ...prev.data,
            overdue_tasks: prev.data.overdue_tasks.filter((t) => t.id !== taskId),
            today_due_tasks: prev.data.today_due_tasks.filter(
              (t) => t.id !== taskId,
            ),
            planned_today_tasks: prev.data.planned_today_tasks.filter(
              (t) => t.id !== taskId,
            ),
          },
        };
      }
      if (prev.kind === "inbox") {
        return {
          ...prev,
          data: {
            ...prev.data,
            tasks: prev.data.tasks.filter((t) => t.id !== taskId),
          },
        };
      }
      if (prev.kind === "upcoming") {
        return {
          ...prev,
          data: {
            ...prev.data,
            groups: prev.data.groups.map((g) => ({
              ...g,
              tasks: g.tasks.filter((t) => t.id !== taskId),
            })),
            later_tasks: prev.data.later_tasks.filter((t) => t.id !== taskId),
          },
        };
      }
      return {
        ...prev,
        data: {
          tasks: prev.data.tasks.filter((t) => t.id !== taskId),
        },
      };
    });
  }

  async function toggleComplete(task: TaskCardDto) {
    const res = await apiFetch<TaskCardDto>(
      `/api/v1/tasks/${task.id}/toggle-complete`,
      {
        method: "POST",
        body: JSON.stringify({
          completed: !task.completed_at_ms,
          version: task.version,
        }),
      },
    );
    if (res.ok && res.data) {
      updateCardEverywhere(res.data);
    }
  }

  async function quickAdd(
    targetProjectId: string,
    parsed: QuickParseResult,
    forceTodayDate?: string,
  ): Promise<boolean> {
    const res = await apiFetch<TaskCardDto>(
      `/api/v1/projects/${targetProjectId}/tasks`,
      {
        method: "POST",
        body: JSON.stringify({
          title: parsed.cleanTitle,
          priority: parsed.priority,
          due_at_ms: parsed.dueAtMs,
          planned_today_date: parsed.plannedTodayDate ?? forceTodayDate,
        }),
      },
    );
    if (!res.ok || !res.data) return false;
    window.location.reload();
    return true;
  }

  return (
    <div className="mx-auto max-w-4xl p-6 space-y-6">
      {state.kind === "today" && (
        <>
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2.5">
              <Sun className="size-6 text-amber-500" />
              <div>
                <h1 className="text-xl font-bold tracking-tight">今日聚焦</h1>
                <p className="text-xs text-muted-foreground">
                  自动汇聚你名下及个人清单中的 {state.data.date} 到期与计划任务
                </p>
              </div>
            </div>
          </div>

          <InlineTaskCreator
            placeholder="快速记一条今日待办，支持 明天 / !1 / !2…"
            onCreate={(p) =>
              quickAdd(state.inboxProjectId, p, state.data.date)
            }
          />

          {state.data.overdue_tasks.length > 0 && (
            <section className="space-y-2">
              <div className="flex items-center gap-1.5 text-xs font-semibold text-rose-600">
                <AlertCircle className="size-4" />
                <span>已逾期 ({state.data.overdue_tasks.length})</span>
              </div>
              <div className="space-y-2">
                {state.data.overdue_tasks.map((t) => (
                  <TaskCard
                    key={t.id}
                    task={t}
                    showProjectBadge
                    onOpen={(x) => setActiveTaskId(x.id)}
                    onToggleComplete={(x) => void toggleComplete(x)}
                  />
                ))}
              </div>
            </section>
          )}

          <section className="space-y-2">
            <div className="flex items-center gap-2 text-xs font-semibold text-foreground">
              <span>今日到期 ({state.data.today_due_tasks.length})</span>
            </div>
            {state.data.today_due_tasks.length === 0 ? (
              <p className="rounded-lg border border-dashed py-4 text-center text-xs text-muted-foreground">
                今日暂无到期任务
              </p>
            ) : (
              <div className="space-y-2">
                {state.data.today_due_tasks.map((t) => (
                  <TaskCard
                    key={t.id}
                    task={t}
                    showProjectBadge
                    onOpen={(x) => setActiveTaskId(x.id)}
                    onToggleComplete={(x) => void toggleComplete(x)}
                  />
                ))}
              </div>
            )}
          </section>

          <section className="space-y-2">
            <div className="flex items-center gap-2 text-xs font-semibold text-foreground">
              <span>计划今天处理 ({state.data.planned_today_tasks.length})</span>
            </div>
            {state.data.planned_today_tasks.length === 0 ? (
              <p className="rounded-lg border border-dashed py-4 text-center text-xs text-muted-foreground">
                可在任意任务详情中点击「加入今日聚焦」
              </p>
            ) : (
              <div className="space-y-2">
                {state.data.planned_today_tasks.map((t) => (
                  <TaskCard
                    key={t.id}
                    task={t}
                    showProjectBadge
                    onOpen={(x) => setActiveTaskId(x.id)}
                    onToggleComplete={(x) => void toggleComplete(x)}
                  />
                ))}
              </div>
            )}
          </section>
        </>
      )}

      {state.kind === "inbox" && (
        <>
          <div className="flex items-center gap-2.5">
            <Inbox className="size-6 text-indigo-500" />
            <div>
              <h1 className="text-xl font-bold tracking-tight">收集箱</h1>
              <p className="text-xs text-muted-foreground">
                先记录后整理，随时通过侧边栏拖拽或详情归属分类到清单与看板
              </p>
            </div>
          </div>
          <InlineTaskCreator
            autoFocus
            placeholder="记录一条想法或待办，回车连续录入…"
            onCreate={(p) => quickAdd(state.data.project.id, p)}
          />
          <div className="space-y-2">
            {state.data.tasks.map((t) => (
              <TaskCard
                key={t.id}
                task={t}
                onOpen={(x) => setActiveTaskId(x.id)}
                onToggleComplete={(x) => void toggleComplete(x)}
              />
            ))}
            {state.data.tasks.length === 0 && (
              <p className="rounded-lg border border-dashed py-8 text-center text-xs text-muted-foreground">
                收集箱已清空
              </p>
            )}
          </div>
        </>
      )}

      {state.kind === "upcoming" && (
        <>
          <div className="flex items-center gap-2.5">
            <CalendarDays className="size-6 text-sky-500" />
            <div>
              <h1 className="text-xl font-bold tracking-tight">未来 7 天日程</h1>
              <p className="text-xs text-muted-foreground">
                按截止日期分组预览近一周及更晚期的待办安排
              </p>
            </div>
          </div>
          <div className="space-y-5">
            {state.data.groups.map((grp) => (
              <section key={grp.date} className="space-y-2">
                <div className="flex items-center gap-2 text-xs font-semibold">
                  <span>{grp.label}</span>
                  <Badge variant="secondary" className="text-[10px]">
                    {grp.tasks.length}
                  </Badge>
                </div>
                {grp.tasks.length > 0 && (
                  <div className="space-y-2">
                    {grp.tasks.map((t) => (
                      <TaskCard
                        key={t.id}
                        task={t}
                        showProjectBadge
                        onOpen={(x) => setActiveTaskId(x.id)}
                        onToggleComplete={(x) => void toggleComplete(x)}
                      />
                    ))}
                  </div>
                )}
              </section>
            ))}
          </div>
        </>
      )}

      {state.kind === "created" && (
        <>
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2.5">
              <UserCheck className="size-6 text-emerald-600" />
              <div>
                <h1 className="text-xl font-bold tracking-tight">我创建的任务</h1>
                <p className="text-xs text-muted-foreground">
                  跨所有个人清单与共享看板跟踪我发起的事项
                </p>
              </div>
            </div>
            <select
              value={projectFilter}
              onChange={(e) => setProjectFilter(e.target.value)}
              className="h-8 rounded-md border bg-card px-2 text-xs"
            >
              <option value="all">全部空间</option>
              {Array.from(
                new Map(
                  state.data.tasks.map((t) => [t.project_id, t.project_name]),
                ).entries(),
              ).map(([pid, pname]) => (
                <option key={pid} value={pid}>
                  {pname}
                </option>
              ))}
            </select>
          </div>
          <div className="space-y-2">
            {state.data.tasks
              .filter(
                (t) =>
                  projectFilter === "all" || t.project_id === projectFilter,
              )
              .map((t) => (
                <TaskCard
                  key={t.id}
                  task={t}
                  showProjectBadge
                  onOpen={(x) => setActiveTaskId(x.id)}
                  onToggleComplete={(x) => void toggleComplete(x)}
                />
              ))}
          </div>
        </>
      )}

      <TaskDetailDrawer
        taskId={activeTaskId}
        currentUserId={currentUserId}
        canEdit
        canComment
        canDelete
        onClose={() => setActiveTaskId(null)}
        onTaskUpdated={updateCardEverywhere}
        onTaskDeleted={removeTaskEverywhere}
      />
    </div>
  );
}
