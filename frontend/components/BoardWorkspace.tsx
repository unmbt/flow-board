"use client";

import * as React from "react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Archive,
  CalendarPlus,
  ChevronDown,
  Columns3,
  Filter,
  List,
  Plus,
  RotateCcw,
  Trash2,
  UserPlus,
  Users,
  X,
} from "lucide-react";
import type {
  ColumnDto,
  EditLockDto,
  PresenceMemberDto,
  ProjectBoardResp,
  SyncProjectResp,
  TaskCardDto,
} from "@/lib/api.client";
import { apiFetch } from "@/lib/http";
import { formatLocalDate, type QuickParseResult } from "@/lib/quick-parse";
import { UserAvatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { NativeSelect } from "@/components/ui/select";
import { ColumnDeleteModal } from "@/components/ColumnDeleteModal";
import { InlineTaskCreator } from "@/components/InlineTaskCreator";
import { ProjectShareModal } from "@/components/ProjectShareModal";
import { TaskCard } from "@/components/TaskCard";
import { TaskDetailDrawer } from "@/components/TaskDetailDrawer";
import { cn } from "@/lib/utils";

export function BoardWorkspace({
  initialBoard,
  currentUserId,
}: {
  initialBoard: ProjectBoardResp;
  currentUserId: string;
}) {
  const [board, setBoard] = useState<ProjectBoardResp>(initialBoard);
  const [viewMode, setViewMode] = useState<"board" | "list">(
    initialBoard.project.default_view === "list" ? "list" : "board",
  );
  const [activeTaskId, setActiveTaskId] = useState<string | null>(null);
  const [selectedIds, setSelectedIds] = useState<string[]>([]);
  const [completingIds, setCompletingIds] = useState<string[]>([]);

  // Filters
  const [onlyMine, setOnlyMine] = useState(false);
  const [onlyOverdue, setOnlyOverdue] = useState(false);
  const [hideCompleted, setHideCompleted] = useState(false);
  const [filterPriority, setFilterPriority] = useState<string>("all");
  const [filterTagId, setFilterTagId] = useState<string>("all");

  // Older Done > 7d expansion
  const [olderDoneTasks, setOlderDoneTasks] = useState<TaskCardDto[]>([]);
  const [olderDoneExpanded, setOlderDoneExpanded] = useState(false);

  // Presence & Locks via 12s visible-tab /sync
  const [onlineMembers, setOnlineMembers] = useState<PresenceMemberDto[]>([]);
  const [activeLocks, setActiveLocks] = useState<EditLockDto[]>([]);
  const lastSyncTimeRef = useRef<string>("0");

  // Column add & delete guard
  const [newColName, setNewColName] = useState("");
  const [colDeleteTarget, setColDeleteTarget] = useState<{
    column: ColumnDto;
    taskCount: number;
  } | null>(null);
  const [shareOpen, setShareOpen] = useState(false);

  // 5-second Undo Toast
  const [undoToast, setUndoToast] = useState<{
    taskId: string;
    title: string;
  } | null>(null);
  const [errorBanner, setErrorBanner] = useState<string | null>(null);

  const myRole = board.project.role;
  const canEdit = myRole === "owner" || myRole === "admin" || myRole === "member";
  const canManageCols = myRole === "owner" || myRole === "admin";
  const canComment =
    canEdit || (myRole === "viewer" && board.project.viewer_can_comment);

  const reloadBoard = useCallback(async () => {
    const res = await apiFetch<ProjectBoardResp>(
      `/api/v1/projects/${board.project.id}/board`,
    );
    if (res.ok && res.data) {
      setBoard(res.data);
    }
  }, [board.project.id]);

  // 12s visible-tab /sync polling for green breathing presence + delta updates
  useEffect(() => {
    if (board.project.kind !== "shared") return;
    let stopped = false;

    async function doSync() {
      if (
        stopped ||
        (typeof document !== "undefined" &&
          document.visibilityState === "hidden")
      ) {
        return;
      }
      const res = await apiFetch<SyncProjectResp>(
        `/api/v1/projects/${board.project.id}/sync`,
        {
          method: "POST",
          body: JSON.stringify({
            active_task_id: activeTaskId ?? undefined,
            since_updated_at_ms:
              lastSyncTimeRef.current !== "0"
                ? lastSyncTimeRef.current
                : undefined,
          }),
        },
      );
      if (!res.ok || !res.data || stopped) return;
      lastSyncTimeRef.current = res.data.server_time_ms;
      setOnlineMembers(res.data.online_members);
      setActiveLocks(res.data.active_locks);
      if (
        res.data.changed_tasks.length > 0 ||
        res.data.deleted_task_ids.length > 0
      ) {
        const deletedSet = new Set(res.data.deleted_task_ids);
        const changedMap = new Map(
          res.data.changed_tasks.map((t) => [t.id, t]),
        );
        setBoard((prev) => {
          const updated = prev.tasks
            .filter((t) => !deletedSet.has(t.id))
            .map((t) => changedMap.get(t.id) ?? t);
          for (const ct of res.data!.changed_tasks) {
            if (!updated.some((t) => t.id === ct.id)) {
              updated.push(ct);
            }
          }
          return { ...prev, tasks: updated };
        });
      }
    }

    void doSync();
    const timer = setInterval(() => void doSync(), 12_000);
    return () => {
      stopped = true;
      clearInterval(timer);
    };
  }, [board.project.id, board.project.kind, activeTaskId]);

  const filteredTasks = useMemo(() => {
    const now = Date.now();
    return board.tasks.filter((t) => {
      if (hideCompleted && t.completed_at_ms) return false;
      if (onlyMine && !t.assignees.some((a) => a.id === currentUserId))
        return false;
      if (
        onlyOverdue &&
        (t.completed_at_ms || !t.due_at_ms || Number(t.due_at_ms) >= now)
      ) {
        return false;
      }
      if (filterPriority !== "all" && t.priority !== Number(filterPriority))
        return false;
      if (
        filterTagId !== "all" &&
        !t.tags.some((tg) => tg.id === filterTagId)
      )
        return false;
      return true;
    });
  }, [
    board.tasks,
    hideCompleted,
    onlyMine,
    onlyOverdue,
    filterPriority,
    filterTagId,
    currentUserId,
  ]);

  const lockHolderByTask = useMemo(() => {
    const m = new Map<string, string>();
    for (const l of activeLocks) {
      if (l.holder_user_id !== currentUserId) {
        m.set(l.task_id, l.holder_name);
      }
    }
    return m;
  }, [activeLocks, currentUserId]);

  async function handleCreateTask(
    columnId: string,
    parsed: QuickParseResult,
  ): Promise<boolean> {
    const res = await apiFetch<TaskCardDto>(
      `/api/v1/projects/${board.project.id}/tasks`,
      {
        method: "POST",
        body: JSON.stringify({
          title: parsed.cleanTitle,
          column_id: columnId,
          priority: parsed.priority,
          due_at_ms: parsed.dueAtMs,
          planned_today_date: parsed.plannedTodayDate,
          assignee_ids:
            parsed.assigneeIds.length > 0 ? parsed.assigneeIds : undefined,
          tag_ids: parsed.tagIds.length > 0 ? parsed.tagIds : undefined,
        }),
      },
    );
    if (!res.ok || !res.data) {
      setErrorBanner(res.problem?.detail || "创建任务失败");
      return false;
    }
    setBoard((prev) => ({ ...prev, tasks: [...prev.tasks, res.data!] }));
    return true;
  }

  async function handleToggleComplete(task: TaskCardDto) {
    if (!canEdit) return;
    const nextDone = !task.completed_at_ms;
    if (nextDone) {
      setCompletingIds((prev) => [...prev, task.id]);
      await new Promise((r) => setTimeout(r, 450));
      setCompletingIds((prev) => prev.filter((id) => id !== task.id));
    }
    const res = await apiFetch<TaskCardDto>(
      `/api/v1/tasks/${task.id}/toggle-complete`,
      {
        method: "POST",
        body: JSON.stringify({ completed: nextDone, version: task.version }),
      },
    );
    if (!res.ok || !res.data) {
      setErrorBanner(res.problem?.detail || "状态更新失败");
      await reloadBoard();
      return;
    }
    setBoard((prev) => ({
      ...prev,
      tasks: prev.tasks.map((t) => (t.id === task.id ? res.data! : t)),
    }));
  }

  async function handleQuickAction(
    task: TaskCardDto,
    action: "assign_me" | "due_today" | "cycle_priority",
  ) {
    let payload: Record<string, unknown> = { version: task.version };
    if (action === "assign_me") {
      const ids = task.assignees.map((a) => a.id);
      payload.assignee_ids = ids.includes(currentUserId)
        ? ids.filter((id) => id !== currentUserId)
        : [...ids, currentUserId];
    } else if (action === "due_today") {
      const d = new Date();
      const endMs = new Date(
        d.getFullYear(),
        d.getMonth(),
        d.getDate(),
        23,
        59,
        0,
      ).getTime();
      payload.due_at_ms = String(endMs);
      payload.planned_today_date = formatLocalDate(d);
    } else {
      payload.priority = (task.priority % 4) + 1;
    }
    const res = await apiFetch<TaskCardDto>(`/api/v1/tasks/${task.id}`, {
      method: "PATCH",
      body: JSON.stringify(payload),
    });
    if (res.ok && res.data) {
      setBoard((prev) => ({
        ...prev,
        tasks: prev.tasks.map((t) => (t.id === task.id ? res.data! : t)),
      }));
    }
  }

  function handleCardDragStart(
    e: React.DragEvent<HTMLDivElement>,
    task: TaskCardDto,
  ) {
    e.dataTransfer.setData(
      "application/x-flowboard-task",
      JSON.stringify({
        id: task.id,
        version: task.version,
        title: task.title,
        projectId: task.project_id,
        projectKind: task.project_kind,
      }),
    );
  }

  async function handleDropIntoColumn(
    e: React.DragEvent<HTMLElement>,
    targetColId: string,
    afterTaskId?: string,
  ) {
    e.preventDefault();
    if (!canEdit) return;
    const raw = e.dataTransfer.getData("application/x-flowboard-task");
    if (!raw) return;
    try {
      const payload = JSON.parse(raw) as { id: string; version: number };
      const res = await apiFetch<TaskCardDto>(
        `/api/v1/tasks/${payload.id}/move`,
        {
          method: "POST",
          body: JSON.stringify({
            target_column_id: targetColId,
            after_task_id: afterTaskId,
            version: payload.version,
          }),
        },
      );
      if (res.ok && res.data) {
        setBoard((prev) => ({
          ...prev,
          tasks: prev.tasks.map((t) => (t.id === payload.id ? res.data! : t)),
        }));
      } else {
        await reloadBoard();
      }
    } catch {
      // ignore invalid drag
    }
  }

  async function handleDeleteColumn(col: ColumnDto, migrateToId?: string) {
    const qs = migrateToId
      ? `?migrate_to_column_id=${encodeURIComponent(migrateToId)}`
      : "";
    const res = await apiFetch(
      `/api/v1/projects/${board.project.id}/columns/${col.id}${qs}`,
      { method: "DELETE" },
    );
    if (res.status === 409 && !migrateToId) {
      const cnt =
        typeof res.problem?.task_count === "number"
          ? res.problem.task_count
          : board.tasks.filter((t) => t.column_id === col.id).length;
      setColDeleteTarget({ column: col, taskCount: cnt });
      return;
    }
    if (!res.ok) {
      setErrorBanner(res.problem?.detail || "删除分栏失败");
      return;
    }
    setColDeleteTarget(null);
    await reloadBoard();
  }

  async function handleBatchOp(opPayload: Record<string, unknown>) {
    if (selectedIds.length === 0) return;
    const res = await apiFetch("/api/v1/tasks/batch", {
      method: "POST",
      body: JSON.stringify({ task_ids: selectedIds, ...opPayload }),
    });
    if (res.ok) {
      setSelectedIds([]);
      await reloadBoard();
    } else {
      setErrorBanner(res.problem?.detail || "批量操作失败");
    }
  }

  function handleTaskDeleted(deletedId: string) {
    const removed = board.tasks.find((t) => t.id === deletedId);
    setBoard((prev) => ({
      ...prev,
      tasks: prev.tasks.filter((t) => t.id !== deletedId),
    }));
    setUndoToast({ taskId: deletedId, title: removed?.title ?? "任务" });
    setTimeout(() => {
      setUndoToast((cur) => (cur?.taskId === deletedId ? null : cur));
    }, 5500);
  }

  const parseMembers = useMemo(
    () =>
      board.members.map((m) => ({
        id: m.user_id,
        display_name: m.display_name,
        email: m.email,
      })),
    [board.members],
  );

  return (
    <div className="flex h-full flex-col overflow-hidden">
      {/* Workspace Project Header & Filters */}
      <div className="shrink-0 border-b bg-card px-4 py-3 space-y-2.5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-2.5">
            <span
              className="size-3 rounded-full"
              style={{ backgroundColor: board.project.color }}
            />
            <h1 className="text-lg font-bold tracking-tight">
              {board.project.name}
            </h1>
            <Badge variant="outline" className="text-[11px] capitalize">
              {board.project.role}
            </Badge>
            {board.project.announcement && (
              <span className="hidden md:inline-block text-xs text-muted-foreground max-w-md truncate">
                · {board.project.announcement}
              </span>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {/* Green Breathing Presence Avatars */}
            {board.project.kind === "shared" && onlineMembers.length > 0 && (
              <div
                className="flex items-center -space-x-1.5 mr-1"
                title={`当前在线 (${onlineMembers.length} 人)`}
              >
                {onlineMembers.slice(0, 6).map((pm) => (
                  <div key={pm.user_id} className="relative">
                    <UserAvatar
                      name={pm.display_name}
                      color={pm.avatar_color}
                      size="sm"
                      online
                    />
                  </div>
                ))}
              </div>
            )}

            {board.project.kind === "shared" && (
              <Button
                size="sm"
                variant="outline"
                className="h-8 gap-1.5 text-xs"
                onClick={() => setShareOpen(true)}
              >
                <Users className="size-3.5" />
                <span>成员与邀请 ({board.members.length})</span>
              </Button>
            )}

            <div className="inline-flex rounded-lg border bg-muted p-0.5 text-xs">
              <button
                type="button"
                onClick={() => setViewMode("board")}
                className={cn(
                  "inline-flex items-center gap-1 rounded-md px-2.5 py-1 font-medium cursor-pointer",
                  viewMode === "board" && "bg-background shadow-xs",
                )}
              >
                <Columns3 className="size-3.5" />
                看板
              </button>
              <button
                type="button"
                onClick={() => setViewMode("list")}
                className={cn(
                  "inline-flex items-center gap-1 rounded-md px-2.5 py-1 font-medium cursor-pointer",
                  viewMode === "list" && "bg-background shadow-xs",
                )}
              >
                <List className="size-3.5" />
                清单
              </button>
            </div>
          </div>
        </div>

        {/* Filter Bar */}
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <Filter className="size-3.5 text-muted-foreground" />
          <Button
            size="sm"
            variant={onlyMine ? "default" : "outline"}
            className="h-7 text-xs"
            onClick={() => setOnlyMine((v) => !v)}
          >
            只看我的
          </Button>
          <Button
            size="sm"
            variant={onlyOverdue ? "destructive" : "outline"}
            className="h-7 text-xs"
            onClick={() => setOnlyOverdue((v) => !v)}
          >
            仅逾期
          </Button>
          <Button
            size="sm"
            variant={hideCompleted ? "secondary" : "outline"}
            className="h-7 text-xs"
            onClick={() => setHideCompleted((v) => !v)}
          >
            隐藏已完成
          </Button>

          <NativeSelect
            value={filterPriority}
            onChange={(e) => setFilterPriority(e.target.value)}
            className="h-7 w-28 text-xs"
          >
            <option value="all">全部优先级</option>
            <option value="1">P1 紧急</option>
            <option value="2">P2 高</option>
            <option value="3">P3 中</option>
            <option value="4">P4 低</option>
          </NativeSelect>

          {board.tags.length > 0 && (
            <NativeSelect
              value={filterTagId}
              onChange={(e) => setFilterTagId(e.target.value)}
              className="h-7 w-28 text-xs"
            >
              <option value="all">全部标签</option>
              {board.tags.map((tg) => (
                <option key={tg.id} value={tg.id}>
                  #{tg.name}
                </option>
              ))}
            </NativeSelect>
          )}

          {selectedIds.length > 0 && (
            <span className="ml-auto text-[11px] font-medium text-primary">
              已按 Shift 多选 {selectedIds.length} 项（可批量操作）
            </span>
          )}
        </div>

        {errorBanner && (
          <div className="flex items-center justify-between rounded-md border border-destructive/30 bg-destructive/10 px-3 py-1.5 text-xs text-destructive">
            <span>{errorBanner}</span>
            <button
              type="button"
              onClick={() => setErrorBanner(null)}
              className="cursor-pointer"
            >
              <X className="size-3.5" />
            </button>
          </div>
        )}
      </div>

      {/* Board or List Body */}
      {viewMode === "board" ? (
        <div className="flex-1 overflow-x-auto overflow-y-hidden p-4">
          <div className="flex h-full items-start gap-4">
            {board.columns.map((col) => {
              const colTasks = filteredTasks
                .filter((t) => t.column_id === col.id)
                .sort((a, b) =>
                  a.position < b.position ? -1 : a.position > b.position ? 1 : 0,
                );
              const wipExceeded =
                col.wip_limit !== null && colTasks.length > col.wip_limit;

              return (
                <section
                  key={col.id}
                  data-column-id={col.id}
                  onDragOver={(e) => e.preventDefault()}
                  onDrop={(e) =>
                    void handleDropIntoColumn(
                      e,
                      col.id,
                      colTasks[colTasks.length - 1]?.id,
                    )
                  }
                  className="flex max-h-full w-80 shrink-0 flex-col rounded-xl border bg-slate-100/80 p-2.5"
                >
                  <div className="flex items-center justify-between px-1 pb-2">
                    <div className="flex items-center gap-2">
                      <span
                        className="size-2.5 rounded-full"
                        style={{ backgroundColor: col.color }}
                      />
                      <h2 className="text-xs font-bold text-foreground">
                        {col.name}
                      </h2>
                      <Badge
                        variant={wipExceeded ? "destructive" : "secondary"}
                        className="h-4 px-1.5 text-[10px]"
                      >
                        {colTasks.length}
                        {col.wip_limit !== null ? `/${col.wip_limit}` : ""}
                      </Badge>
                    </div>
                    {canManageCols && board.columns.length > 1 && (
                      <button
                        type="button"
                        onClick={() => void handleDeleteColumn(col)}
                        className="text-muted-foreground hover:text-destructive cursor-pointer"
                        title="删除分栏"
                      >
                        <Trash2 className="size-3.5" />
                      </button>
                    )}
                  </div>

                  <div className="flex-1 overflow-y-auto space-y-2 pr-0.5">
                    {colTasks.map((task) => (
                      <TaskCard
                        key={task.id}
                        task={task}
                        canEdit={canEdit}
                        selected={selectedIds.includes(task.id)}
                        isActiveDetail={activeTaskId === task.id}
                        completing={completingIds.includes(task.id)}
                        presenceHolderName={lockHolderByTask.get(task.id)}
                        onOpen={(t) => setActiveTaskId(t.id)}
                        onShiftToggleSelect={(tid) =>
                          setSelectedIds((prev) =>
                            prev.includes(tid)
                              ? prev.filter((x) => x !== tid)
                              : [...prev, tid],
                          )
                        }
                        onToggleComplete={(t) => void handleToggleComplete(t)}
                        onQuickAction={(t, act) =>
                          void handleQuickAction(t, act)
                        }
                        onDragStart={handleCardDragStart}
                      />
                    ))}

                    {col.is_done_column && board.older_done_count > 0 && (
                      <div className="pt-1">
                        <button
                          type="button"
                          onClick={async () => {
                            if (olderDoneExpanded) {
                              setOlderDoneExpanded(false);
                              return;
                            }
                            const res = await apiFetch<{
                              items: TaskCardDto[];
                            }>(
                              `/api/v1/projects/${board.project.id}/archived-done?limit=50`,
                            );
                            if (res.ok && res.data) {
                              setOlderDoneTasks(res.data.items);
                              setOlderDoneExpanded(true);
                            }
                          }}
                          className="flex w-full items-center justify-center gap-1 rounded-md border border-dashed py-1.5 text-[11px] text-muted-foreground hover:bg-background cursor-pointer"
                        >
                          <ChevronDown className="size-3.5" />
                          {olderDoneExpanded
                            ? "收起 7 天前已完成任务"
                            : `查看 7 天前已完成 (${board.older_done_count})`}
                        </button>
                        {olderDoneExpanded && (
                          <div className="mt-2 space-y-1.5">
                            {olderDoneTasks.map((ot) => (
                              <TaskCard
                                key={ot.id}
                                task={ot}
                                canEdit={canEdit}
                                onOpen={(t) => setActiveTaskId(t.id)}
                                onToggleComplete={(t) =>
                                  void handleToggleComplete(t)
                                }
                              />
                            ))}
                          </div>
                        )}
                      </div>
                    )}
                  </div>

                  {canEdit && (
                    <div className="mt-2">
                      <InlineTaskCreator
                        compact
                        placeholder={`添加任务至「${col.name}」…`}
                        members={parseMembers}
                        tags={board.tags}
                        onCreate={(parsed) => handleCreateTask(col.id, parsed)}
                      />
                    </div>
                  )}
                </section>
              );
            })}

            {canManageCols && (
              <form
                onSubmit={async (e) => {
                  e.preventDefault();
                  if (!newColName.trim()) return;
                  const r = await apiFetch(
                    `/api/v1/projects/${board.project.id}/columns`,
                    {
                      method: "POST",
                      body: JSON.stringify({ name: newColName.trim() }),
                    },
                  );
                  if (r.ok) {
                    setNewColName("");
                    await reloadBoard();
                  }
                }}
                className="flex w-64 shrink-0 items-center gap-1.5 rounded-xl border border-dashed bg-card/70 p-2.5"
              >
                <Input
                  value={newColName}
                  onChange={(e) => setNewColName(e.target.value)}
                  placeholder="+ 新增工作流分栏"
                  className="h-8 text-xs"
                />
                <Button type="submit" size="sm" variant="secondary" className="h-8">
                  <Plus className="size-3.5" />
                </Button>
              </form>
            )}
          </div>
        </div>
      ) : (
        /* List View sharing the exact same board state */
        <div className="flex-1 overflow-y-auto p-4 max-w-4xl w-full mx-auto space-y-4">
          {canEdit && board.columns[0] && (
            <InlineTaskCreator
              members={parseMembers}
              tags={board.tags}
              onCreate={(parsed) =>
                handleCreateTask(board.columns[0].id, parsed)
              }
            />
          )}
          <div className="rounded-xl border bg-card divide-y">
            {filteredTasks.map((t) => (
              <div
                key={t.id}
                onClick={(e) => {
                  if (e.shiftKey) {
                    setSelectedIds((prev) =>
                      prev.includes(t.id)
                        ? prev.filter((x) => x !== t.id)
                        : [...prev, t.id],
                    );
                    return;
                  }
                  setActiveTaskId(t.id);
                }}
                className="flex items-center justify-between gap-3 px-4 py-2.5 text-sm hover:bg-muted/40 cursor-pointer"
              >
                <div className="flex items-center gap-2.5 min-w-0">
                  <div onClick={(e) => e.stopPropagation()}>
                    <Checkbox
                      checked={Boolean(t.completed_at_ms)}
                      disabled={!canEdit}
                      onCheckedChange={() => void handleToggleComplete(t)}
                    />
                  </div>
                  <span
                    className={cn(
                      "truncate font-medium",
                      t.completed_at_ms && "line-through text-muted-foreground",
                    )}
                  >
                    {t.title}
                  </span>
                  <Badge variant="outline" className="text-[10px]">
                    {t.column_name}
                  </Badge>
                </div>
                <div className="flex items-center gap-2 shrink-0 text-xs text-muted-foreground">
                  {t.due_at_ms && (
                    <span>
                      {new Date(Number(t.due_at_ms)).toLocaleDateString()}
                    </span>
                  )}
                  <Badge variant="secondary" className="text-[10px]">
                    P{t.priority}
                  </Badge>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Floating Shift Multi-Select Batch Bar */}
      {selectedIds.length > 0 && canEdit && (
        <div className="fixed bottom-5 left-1/2 z-40 flex -translate-x-1/2 items-center gap-2 rounded-full border bg-slate-900 px-4 py-2 text-xs text-white shadow-2xl">
          <span className="font-semibold">已选 {selectedIds.length} 项</span>
          <Button
            size="sm"
            variant="secondary"
            className="h-7 text-xs"
            onClick={() => void handleBatchOp({ op: "shift_due_days", shift_days: 1 })}
          >
            <CalendarPlus className="mr-1 size-3.5" />
            顺延 1 天
          </Button>
          <Button
            size="sm"
            variant="secondary"
            className="h-7 text-xs"
            onClick={() =>
              void handleBatchOp({ op: "assign", assignee_id: currentUserId })
            }
          >
            <UserPlus className="mr-1 size-3.5" />
            指派给我
          </Button>
          <Button
            size="sm"
            variant="secondary"
            className="h-7 text-xs"
            onClick={() => void handleBatchOp({ op: "archive", archived: true })}
          >
            <Archive className="mr-1 size-3.5" />
            批量归档
          </Button>
          <button
            type="button"
            className="ml-1 text-slate-300 hover:text-white cursor-pointer"
            onClick={() => setSelectedIds([])}
          >
            <X className="size-4" />
          </button>
        </div>
      )}

      {/* 5-second Undo Toast */}
      {undoToast && (
        <div className="fixed bottom-5 right-5 z-40 flex items-center gap-3 rounded-lg border bg-slate-900 px-4 py-2.5 text-xs text-white shadow-xl">
          <span>已删除「{undoToast.title}」</span>
          <Button
            size="sm"
            variant="secondary"
            className="h-6 px-2 text-[11px]"
            onClick={async () => {
              const r = await apiFetch(
                `/api/v1/tasks/${undoToast.taskId}/restore`,
                { method: "POST" },
              );
              if (r.ok) {
                setUndoToast(null);
                await reloadBoard();
              }
            }}
          >
            <RotateCcw className="mr-1 size-3" />
            撤销
          </Button>
        </div>
      )}

      <TaskDetailDrawer
        taskId={activeTaskId}
        currentUserId={currentUserId}
        members={board.members}
        tags={board.tags}
        canEdit={canEdit}
        canComment={canComment}
        canDelete={canEdit}
        onClose={() => setActiveTaskId(null)}
        onTaskUpdated={(card) => {
          setBoard((prev) => ({
            ...prev,
            tasks: prev.tasks.map((t) => (t.id === card.id ? card : t)),
          }));
        }}
        onTaskDeleted={handleTaskDeleted}
      />

      <ProjectShareModal
        open={shareOpen}
        projectId={board.project.id}
        projectName={board.project.name}
        myRole={board.project.role}
        currentUserId={currentUserId}
        onClose={() => setShareOpen(false)}
        onMembersChanged={() => void reloadBoard()}
      />

      <ColumnDeleteModal
        open={Boolean(colDeleteTarget)}
        column={colDeleteTarget?.column ?? null}
        otherColumns={board.columns.filter(
          (c) => c.id !== colDeleteTarget?.column.id,
        )}
        taskCount={colDeleteTarget?.taskCount ?? 0}
        onClose={() => setColDeleteTarget(null)}
        onConfirmMigrate={async (targetId) => {
          if (!colDeleteTarget) return;
          await handleDeleteColumn(colDeleteTarget.column, targetId);
        }}
      />
    </div>
  );
}
