"use client";

import * as React from "react";
import { useCallback, useEffect, useState } from "react";
import {
  Bell,
  CalendarDays,
  CheckCheck,
  ChevronDown,
  ChevronRight,
  FolderKanban,
  Inbox,
  ListTodo,
  LogOut,
  Menu,
  Plus,
  Search,
  Sparkles,
  Star,
  Sun,
  Trash2,
  UserCheck,
} from "lucide-react";
import type {
  BootstrapResp,
  NotificationsResp,
  ProjectTemplateDto,
  SearchResp,
  TaskCardDto,
  TemplateListResp,
} from "@/lib/api.client";
import { apiFetch, setCachedCsrfToken } from "@/lib/http";
import type { QuickParseResult } from "@/lib/quick-parse";
import { UserAvatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from "@/components/ui/popover";
import { Separator } from "@/components/ui/separator";
import { InlineTaskCreator } from "@/components/InlineTaskCreator";
import { TrashModal } from "@/components/TrashModal";
import { cn } from "@/lib/utils";

export function WorkspaceShell({
  initialBootstrap,
  currentPath: initialCurrentPath = "",
  children,
}: {
  initialBootstrap: BootstrapResp;
  currentPath?: string;
  children: React.ReactNode;
}) {
  const [boot, setBoot] = useState<BootstrapResp>(initialBootstrap);
  const [currentPath, setCurrentPath] = useState(initialCurrentPath);
  const [sidebarOpen, setSidebarOpen] = useState(true);
  const [focusOpen, setFocusOpen] = useState(true);
  const [privateOpen, setPrivateOpen] = useState(true);
  const [sharedOpen, setSharedOpen] = useState(true);

  // Modals
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState("");
  const [searchItems, setSearchItems] = useState<TaskCardDto[]>([]);
  const [searchLoading, setSearchLoading] = useState(false);

  const [quickAddOpen, setQuickAddOpen] = useState(false);
  const [quickAddProjectId, setQuickAddProjectId] = useState(
    initialBootstrap.inbox_project_id,
  );

  const [createProjOpen, setCreateProjOpen] = useState<"private" | "shared" | null>(
    null,
  );
  const [newProjName, setNewProjName] = useState("");
  const [newProjTpl, setNewProjTpl] = useState("agile");
  const [templates, setTemplates] = useState<ProjectTemplateDto[]>([]);

  const [notifs, setNotifs] = useState<NotificationsResp | null>(null);
  const [trashOpen, setTrashOpen] = useState(false);

  // Cross-space privacy confirm dialog
  const [crossDrop, setCrossDrop] = useState<{
    taskId: string;
    taskVersion: number;
    taskTitle: string;
    fromKind: string;
    toProjectId: string;
    toProjectName: string;
    toKind: string;
  } | null>(null);

  useEffect(() => {
    setCachedCsrfToken(initialBootstrap.csrf_token);
    if (!initialCurrentPath && typeof window !== "undefined") {
      setCurrentPath(window.location.pathname);
    }
  }, [initialBootstrap.csrf_token, initialCurrentPath]);

  const refreshBootstrap = useCallback(async () => {
    const res = await apiFetch<BootstrapResp>("/api/v1/bootstrap");
    if (res.ok && res.data) {
      setBoot(res.data);
      setCachedCsrfToken(res.data.csrf_token);
    }
  }, []);

  // Keyboard shortcuts Cmd/Ctrl+K (Search) and Q (Quick Add)
  useEffect(() => {
    function onKeyDown(e: KeyboardEvent) {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setSearchOpen(true);
        return;
      }
      if (
        e.key.toLowerCase() === "q" &&
        !e.metaKey &&
        !e.ctrlKey &&
        !e.altKey &&
        !(
          e.target instanceof HTMLInputElement ||
          e.target instanceof HTMLTextAreaElement ||
          (e.target instanceof HTMLElement && e.target.isContentEditable)
        )
      ) {
        e.preventDefault();
        setQuickAddOpen(true);
      }
    }
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, []);

  // FTS5 search debounce
  useEffect(() => {
    if (!searchOpen) return;
    const trimmed = searchQuery.trim();
    if (!trimmed) {
      setSearchItems([]);
      return;
    }
    const timer = setTimeout(async () => {
      setSearchLoading(true);
      const res = await apiFetch<SearchResp>(
        `/api/v1/search?q=${encodeURIComponent(trimmed)}&limit=20`,
      );
      setSearchLoading(false);
      if (res.ok && res.data) {
        setSearchItems(res.data.items);
      }
    }, 180);
    return () => clearTimeout(timer);
  }, [searchOpen, searchQuery]);

  async function openCreateProject(kind: "private" | "shared") {
    setCreateProjOpen(kind);
    setNewProjName("");
    if (kind === "shared" && templates.length === 0) {
      const res = await apiFetch<TemplateListResp>("/api/v1/templates");
      if (res.ok && res.data) {
        setTemplates(res.data.templates);
      }
    }
  }

  async function handleCreateProject(e: React.FormEvent) {
    e.preventDefault();
    if (!createProjOpen || !newProjName.trim()) return;
    const res = await apiFetch<{ project: { id: string } }>("/api/v1/projects", {
      method: "POST",
      body: JSON.stringify({
        kind: createProjOpen,
        name: newProjName.trim(),
        template_key: createProjOpen === "shared" ? newProjTpl : "blank",
      }),
    });
    if (res.ok && res.data) {
      const targetId = res.data.project.id;
      setCreateProjOpen(null);
      window.location.href =
        createProjOpen === "private"
          ? `/app/lists/${targetId}`
          : `/app/projects/${targetId}`;
    }
  }

  async function handleQuickAddCreate(parsed: QuickParseResult): Promise<boolean> {
    const res = await apiFetch(`/api/v1/projects/${quickAddProjectId}/tasks`, {
      method: "POST",
      body: JSON.stringify({
        title: parsed.cleanTitle,
        priority: parsed.priority,
        due_at_ms: parsed.dueAtMs,
        planned_today_date: parsed.plannedTodayDate,
        assignee_ids:
          parsed.assigneeIds.length > 0 ? parsed.assigneeIds : undefined,
        tag_ids: parsed.tagIds.length > 0 ? parsed.tagIds : undefined,
      }),
    });
    if (res.ok) {
      setQuickAddOpen(false);
      await refreshBootstrap();
      window.location.reload();
      return true;
    }
    return false;
  }

  async function executeCrossSpaceMove(
    taskId: string,
    version: number,
    targetProjectId: string,
    toKind: string,
  ) {
    // Load target project board first to obtain its first column ID
    const boardRes = await apiFetch<{ columns: Array<{ id: string }> }>(
      `/api/v1/projects/${targetProjectId}/board`,
    );
    const targetColId = boardRes.data?.columns[0]?.id;
    if (!targetColId) return;
    const moveRes = await apiFetch(`/api/v1/tasks/${taskId}/move`, {
      method: "POST",
      body: JSON.stringify({
        target_project_id: targetProjectId,
        target_column_id: targetColId,
        version,
      }),
    });
    if (moveRes.ok) {
      window.location.href =
        toKind === "shared"
          ? `/app/projects/${targetProjectId}`
          : toKind === "private"
            ? `/app/lists/${targetProjectId}`
            : "/app/inbox";
    }
  }

  function handleSidebarDrop(
    e: React.DragEvent<HTMLAnchorElement>,
    targetProjId: string,
    targetProjName: string,
    toKind: string,
  ) {
    e.preventDefault();
    const raw = e.dataTransfer.getData("application/x-flowboard-task");
    if (!raw) return;
    try {
      const payload = JSON.parse(raw) as {
        id: string;
        version: number;
        title: string;
        projectId: string;
        projectKind: string;
      };
      if (payload.projectId === targetProjId) return;
      const fromIsPrivate =
        payload.projectKind === "inbox" || payload.projectKind === "private";
      const toIsShared = toKind === "shared";
      const fromIsShared = payload.projectKind === "shared";
      const toIsPrivate = toKind === "inbox" || toKind === "private";

      if ((fromIsPrivate && toIsShared) || (fromIsShared && toIsPrivate)) {
        setCrossDrop({
          taskId: payload.id,
          taskVersion: payload.version,
          taskTitle: payload.title,
          fromKind: payload.projectKind,
          toProjectId: targetProjId,
          toProjectName: targetProjName,
          toKind,
        });
      } else {
        void executeCrossSpaceMove(
          payload.id,
          payload.version,
          targetProjId,
          toKind,
        );
      }
    } catch {
      // ignore invalid drag payload
    }
  }

  const allTargets = [
    { id: boot.inbox_project_id, name: "收集箱", kind: "inbox" },
    ...boot.private_lists.map((l) => ({
      id: l.id,
      name: l.name,
      kind: "private",
    })),
    ...boot.shared_projects.map((p) => ({
      id: p.id,
      name: p.name,
      kind: "shared",
    })),
  ];

  const activeProjectIdMatch = /^\/app\/(?:projects|lists)\/([^/?#]+)/.exec(
    currentPath,
  );
  const currentProjectId = activeProjectIdMatch
    ? activeProjectIdMatch[1]
    : boot.inbox_project_id;

  return (
    <div className="flex h-screen overflow-hidden bg-slate-50/70 text-foreground">
      {/* Collapsible Sidebar */}
      <aside
        className={cn(
          "flex shrink-0 flex-col border-r bg-card transition-all duration-200",
          sidebarOpen ? "w-64" : "w-0 overflow-hidden border-r-0",
        )}
      >
        <div className="flex items-center justify-between px-4 py-3 border-b">
          <a href="/app/today" className="flex items-center gap-2 font-bold text-sm">
            <span className="inline-flex size-6 items-center justify-center rounded-md bg-primary text-primary-foreground text-xs">
              F
            </span>
            <span>FlowBoard</span>
          </a>
          <Button
            size="sm"
            variant="ghost"
            className="h-7 px-2 text-xs text-muted-foreground"
            title="快捷键 Q 快速记录"
            onClick={() => setQuickAddOpen(true)}
          >
            <Plus className="size-4" />
          </Button>
        </div>

        <nav className="flex-1 overflow-y-auto px-2.5 py-3 space-y-4 text-xs">
          {/* Group 1: Personal Focus */}
          <div>
            <button
              type="button"
              onClick={() => setFocusOpen((v) => !v)}
              className="flex w-full items-center justify-between px-2 py-1 text-[11px] font-semibold uppercase tracking-wider text-muted-foreground cursor-pointer"
            >
              <span>个人专注</span>
              {focusOpen ? (
                <ChevronDown className="size-3.5" />
              ) : (
                <ChevronRight className="size-3.5" />
              )}
            </button>
            {focusOpen && (
              <div className="mt-1 space-y-0.5">
                <a
                  href="/app/today"
                  className={cn(
                    "flex items-center justify-between rounded-md px-2.5 py-1.5 font-medium hover:bg-muted",
                    currentPath === "/app/today" && "bg-primary/10 text-primary",
                  )}
                >
                  <span className="flex items-center gap-2">
                    <Sun className="size-4 text-amber-500" />
                    今日聚焦
                  </span>
                  {boot.counts.today > 0 && (
                    <Badge variant="secondary" className="h-4 px-1.5 text-[10px]">
                      {boot.counts.today}
                    </Badge>
                  )}
                </a>
                <a
                  href="/app/inbox"
                  onDragOver={(e) => e.preventDefault()}
                  onDrop={(e) =>
                    handleSidebarDrop(e, boot.inbox_project_id, "收集箱", "inbox")
                  }
                  className={cn(
                    "flex items-center justify-between rounded-md px-2.5 py-1.5 font-medium hover:bg-muted",
                    currentPath === "/app/inbox" && "bg-primary/10 text-primary",
                  )}
                >
                  <span className="flex items-center gap-2">
                    <Inbox className="size-4 text-indigo-500" />
                    收集箱
                  </span>
                  {boot.counts.inbox > 0 && (
                    <Badge variant="secondary" className="h-4 px-1.5 text-[10px]">
                      {boot.counts.inbox}
                    </Badge>
                  )}
                </a>
                <a
                  href="/app/upcoming"
                  className={cn(
                    "flex items-center justify-between rounded-md px-2.5 py-1.5 font-medium hover:bg-muted",
                    currentPath === "/app/upcoming" && "bg-primary/10 text-primary",
                  )}
                >
                  <span className="flex items-center gap-2">
                    <CalendarDays className="size-4 text-sky-500" />
                    未来 7 天
                  </span>
                  {boot.counts.upcoming > 0 && (
                    <Badge variant="secondary" className="h-4 px-1.5 text-[10px]">
                      {boot.counts.upcoming}
                    </Badge>
                  )}
                </a>
                <a
                  href="/app/created"
                  className={cn(
                    "flex items-center justify-between rounded-md px-2.5 py-1.5 font-medium hover:bg-muted",
                    currentPath === "/app/created" && "bg-primary/10 text-primary",
                  )}
                >
                  <span className="flex items-center gap-2">
                    <UserCheck className="size-4 text-emerald-600" />
                    我创建的
                  </span>
                  {boot.counts.created_by_me > 0 && (
                    <Badge variant="secondary" className="h-4 px-1.5 text-[10px]">
                      {boot.counts.created_by_me}
                    </Badge>
                  )}
                </a>
              </div>
            )}
          </div>

          <Separator />

          {/* Group 2: Private Lists */}
          <div>
            <div className="flex items-center justify-between px-2 py-1">
              <button
                type="button"
                onClick={() => setPrivateOpen((v) => !v)}
                className="flex items-center gap-1 text-[11px] font-semibold uppercase tracking-wider text-muted-foreground cursor-pointer"
              >
                {privateOpen ? (
                  <ChevronDown className="size-3.5" />
                ) : (
                  <ChevronRight className="size-3.5" />
                )}
                <span>私人清单</span>
              </button>
              <button
                type="button"
                onClick={() => void openCreateProject("private")}
                className="text-muted-foreground hover:text-foreground cursor-pointer"
                title="新建私人清单"
              >
                <Plus className="size-3.5" />
              </button>
            </div>
            {privateOpen && (
              <div className="mt-1 space-y-0.5">
                {boot.private_lists.map((lst) => (
                  <a
                    key={lst.id}
                    href={`/app/lists/${lst.id}`}
                    onDragOver={(e) => e.preventDefault()}
                    onDrop={(e) =>
                      handleSidebarDrop(e, lst.id, lst.name, "private")
                    }
                    className={cn(
                      "flex items-center justify-between rounded-md px-2.5 py-1.5 font-medium hover:bg-muted",
                      currentPath === `/app/lists/${lst.id}` &&
                        "bg-primary/10 text-primary",
                    )}
                  >
                    <span className="flex items-center gap-2 truncate">
                      <ListTodo
                        className="size-3.5 shrink-0"
                        style={{ color: lst.color }}
                      />
                      <span className="truncate">{lst.name}</span>
                    </span>
                    <span className="flex items-center gap-1">
                      {lst.is_starred && (
                        <Star className="size-3 fill-amber-400 text-amber-400" />
                      )}
                      {lst.open_task_count > 0 && (
                        <span className="text-[10px] text-muted-foreground">
                          {lst.open_task_count}
                        </span>
                      )}
                    </span>
                  </a>
                ))}
                {boot.private_lists.length === 0 && (
                  <p className="px-2.5 py-1 text-[11px] text-muted-foreground">
                    暂无私人清单
                  </p>
                )}
              </div>
            )}
          </div>

          <Separator />

          {/* Group 3: Shared Projects */}
          <div>
            <div className="flex items-center justify-between px-2 py-1">
              <button
                type="button"
                onClick={() => setSharedOpen((v) => !v)}
                className="flex items-center gap-1 text-[11px] font-semibold uppercase tracking-wider text-muted-foreground cursor-pointer"
              >
                {sharedOpen ? (
                  <ChevronDown className="size-3.5" />
                ) : (
                  <ChevronRight className="size-3.5" />
                )}
                <span>团队看板</span>
              </button>
              <button
                type="button"
                onClick={() => void openCreateProject("shared")}
                className="text-muted-foreground hover:text-foreground cursor-pointer"
                title="新建团队看板"
              >
                <Plus className="size-3.5" />
              </button>
            </div>
            {sharedOpen && (
              <div className="mt-1 space-y-0.5">
                {boot.shared_projects.map((proj) => (
                  <a
                    key={proj.id}
                    href={`/app/projects/${proj.id}`}
                    onDragOver={(e) => e.preventDefault()}
                    onDrop={(e) =>
                      handleSidebarDrop(e, proj.id, proj.name, "shared")
                    }
                    className={cn(
                      "flex items-center justify-between rounded-md px-2.5 py-1.5 font-medium hover:bg-muted",
                      currentPath === `/app/projects/${proj.id}` &&
                        "bg-primary/10 text-primary",
                    )}
                  >
                    <span className="flex items-center gap-2 truncate">
                      <FolderKanban
                        className="size-3.5 shrink-0"
                        style={{ color: proj.color }}
                      />
                      <span className="truncate">{proj.name}</span>
                    </span>
                    <span className="flex items-center gap-1">
                      {proj.is_starred && (
                        <Star className="size-3 fill-amber-400 text-amber-400" />
                      )}
                      {proj.open_task_count > 0 && (
                        <span className="text-[10px] text-muted-foreground">
                          {proj.open_task_count}
                        </span>
                      )}
                    </span>
                  </a>
                ))}
              </div>
            )}
          </div>
        </nav>

        {/* Bottom Profile & Trash */}
        <div className="border-t p-2.5 flex items-center justify-between gap-2 text-xs">
          <div className="flex items-center gap-2 min-w-0">
            <UserAvatar
              name={boot.user.display_name}
              color={boot.user.avatar_color}
              size="sm"
            />
            <span className="truncate font-medium">{boot.user.display_name}</span>
          </div>
          <div className="flex items-center gap-1 shrink-0">
            <Button
              size="icon"
              variant="ghost"
              className="size-7 text-muted-foreground"
              title="30 天回收站"
              onClick={() => setTrashOpen(true)}
            >
              <Trash2 className="size-3.5" />
            </Button>
            <Button
              size="icon"
              variant="ghost"
              className="size-7 text-muted-foreground"
              title="退出登录"
              onClick={async () => {
                await apiFetch("/api/v1/auth/logout", { method: "POST" });
                window.location.href = "/login";
              }}
            >
              <LogOut className="size-3.5" />
            </Button>
          </div>
        </div>
      </aside>

      {/* Main Content Area */}
      <div className="flex flex-1 flex-col min-w-0 overflow-hidden">
        <header className="flex h-12 shrink-0 items-center justify-between border-b bg-card px-4">
          <div className="flex items-center gap-2">
            <Button
              size="icon"
              variant="ghost"
              className="size-8"
              onClick={() => setSidebarOpen((v) => !v)}
              aria-label="切换侧边栏"
            >
              <Menu className="size-4" />
            </Button>
            <Button
              variant="outline"
              size="sm"
              className="h-8 gap-2 text-xs text-muted-foreground"
              onClick={() => setSearchOpen(true)}
            >
              <Search className="size-3.5" />
              <span>全局瞬时搜索…</span>
              <kbd className="rounded bg-muted px-1.5 py-0.5 text-[10px]">⌘K</kbd>
            </Button>
          </div>

          <div className="flex items-center gap-2">
            <Button
              size="sm"
              className="h-8 gap-1.5 text-xs"
              onClick={() => setQuickAddOpen(true)}
            >
              <Plus className="size-3.5" />
              <span>速记</span>
              <kbd className="rounded bg-primary-foreground/20 px-1 text-[10px]">
                Q
              </kbd>
            </Button>

            {/* Notifications Bell */}
            <Popover
              onOpenChange={(open) => {
                if (open) {
                  void apiFetch<NotificationsResp>("/api/v1/notifications").then(
                    (r) => {
                      if (r.ok && r.data) setNotifs(r.data);
                    },
                  );
                }
              }}
            >
              <PopoverTrigger asChild>
                <Button
                  size="icon"
                  variant="ghost"
                  className="relative size-8"
                  aria-label="通知中心"
                >
                  <Bell className="size-4" />
                  {boot.counts.unread_notifications > 0 && (
                    <span className="absolute top-1 right-1 inline-flex size-4 items-center justify-center rounded-full bg-rose-500 text-[9px] font-bold text-white">
                      {boot.counts.unread_notifications > 9
                        ? "9+"
                        : boot.counts.unread_notifications}
                    </span>
                  )}
                </Button>
              </PopoverTrigger>
              <PopoverContent align="end" className="w-80 p-0">
                <div className="flex items-center justify-between border-b px-3 py-2">
                  <span className="text-xs font-semibold">通知收件箱</span>
                  <button
                    type="button"
                    className="inline-flex items-center gap-1 text-[11px] text-primary hover:underline cursor-pointer"
                    onClick={async () => {
                      await apiFetch("/api/v1/notifications/read", {
                        method: "POST",
                        body: JSON.stringify({ mark_all: true }),
                      });
                      const r = await apiFetch<NotificationsResp>(
                        "/api/v1/notifications",
                      );
                      if (r.ok && r.data) setNotifs(r.data);
                      await refreshBootstrap();
                    }}
                  >
                    <CheckCheck className="size-3" />
                    全部已读
                  </button>
                </div>
                <div className="max-h-72 overflow-y-auto divide-y">
                  {notifs && notifs.items.length > 0 ? (
                    notifs.items.map((n) => (
                      <div
                        key={n.id}
                        className={cn(
                          "px-3 py-2 text-xs space-y-0.5 cursor-pointer hover:bg-muted/50",
                          !n.read_at_ms && "bg-primary/5",
                        )}
                        onClick={async () => {
                          if (!n.read_at_ms) {
                            await apiFetch("/api/v1/notifications/read", {
                              method: "POST",
                              body: JSON.stringify({ notification_ids: [n.id] }),
                            });
                            await refreshBootstrap();
                          }
                          if (n.project_id) {
                            window.location.href = `/app/projects/${n.project_id}`;
                          }
                        }}
                      >
                        <div className="flex items-center justify-between">
                          <span className="font-medium">{n.title}</span>
                          {!n.read_at_ms && (
                            <span className="size-1.5 rounded-full bg-primary" />
                          )}
                        </div>
                        {n.body && (
                          <p className="text-[11px] text-muted-foreground line-clamp-2">
                            {n.body}
                          </p>
                        )}
                      </div>
                    ))
                  ) : (
                    <div className="px-3 py-6 text-center text-xs text-muted-foreground">
                      暂无通知消息（仅在被指派、@提及、临期或退回时提醒）
                    </div>
                  )}
                </div>
              </PopoverContent>
            </Popover>
          </div>
        </header>

        <main className="flex-1 overflow-y-auto">{children}</main>
      </div>

      {/* Cmd+K Search Dialog */}
      <Dialog open={searchOpen} onOpenChange={setSearchOpen}>
        <DialogContent className="sm:max-w-lg">
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2 text-base">
              <Search className="size-4" />
              全局 FTS5 瞬时搜索
            </DialogTitle>
            <DialogDescription>
              跨你有权限的个人收集箱、清单与团队看板搜索标题、描述、子任务及评论
            </DialogDescription>
          </DialogHeader>
          <Input
            autoFocus
            placeholder="输入关键词开始搜索…"
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
          />
          <div className="max-h-72 overflow-y-auto space-y-1.5">
            {searchLoading && (
              <p className="text-xs text-muted-foreground py-2">搜索中…</p>
            )}
            {!searchLoading && searchQuery.trim() && searchItems.length === 0 && (
              <p className="text-xs text-muted-foreground py-2">
                未找到匹配的任务
              </p>
            )}
            {searchItems.map((item) => (
              <a
                key={item.id}
                href={
                  item.project_kind === "shared"
                    ? `/app/projects/${item.project_id}`
                    : item.project_kind === "private"
                      ? `/app/lists/${item.project_id}`
                      : "/app/inbox"
                }
                className="flex items-center justify-between rounded-md border px-3 py-2 text-xs hover:bg-muted"
              >
                <span className="font-medium truncate">{item.title}</span>
                <Badge variant="secondary" className="shrink-0 text-[10px]">
                  {item.project_name} · {item.column_name}
                </Badge>
              </a>
            ))}
          </div>
        </DialogContent>
      </Dialog>

      {/* Global Q Quick Add Dialog */}
      <Dialog open={quickAddOpen} onOpenChange={setQuickAddOpen}>
        <DialogContent className="sm:max-w-lg">
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2 text-base">
              <Sparkles className="size-4 text-primary" />
              全局速记任务
            </DialogTitle>
            <DialogDescription>
              默认存入「收集箱」，支持自然日期（今天/明天/下周三）与 !1..4 优先级
            </DialogDescription>
          </DialogHeader>
          <div className="flex items-center gap-2 text-xs">
            <span className="text-muted-foreground shrink-0">存入空间：</span>
            <select
              value={quickAddProjectId}
              onChange={(e) => setQuickAddProjectId(e.target.value)}
              className="h-8 flex-1 rounded-md border bg-background px-2 text-xs"
            >
              {allTargets.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.name}
                </option>
              ))}
            </select>
          </div>
          <InlineTaskCreator autoFocus onCreate={handleQuickAddCreate} />
        </DialogContent>
      </Dialog>

      {/* Create List / Shared Project Modal */}
      <Dialog
        open={Boolean(createProjOpen)}
        onOpenChange={(v) => !v && setCreateProjOpen(null)}
      >
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>
              {createProjOpen === "private" ? "新建私人清单" : "新建团队看板项目"}
            </DialogTitle>
            <DialogDescription>
              {createProjOpen === "private"
                ? "仅自己可见，支持自由切换到看板视图"
                : "选择内置模板快速初始化工作流分栏与示例任务"}
            </DialogDescription>
          </DialogHeader>
          <form onSubmit={handleCreateProject} className="space-y-4">
            <div className="space-y-1.5">
              <label className="text-xs font-medium">项目名称</label>
              <Input
                required
                autoFocus
                placeholder={
                  createProjOpen === "private"
                    ? "例如：个人学习与阅读"
                    : "例如：Q4 产品研发看板"
                }
                value={newProjName}
                onChange={(e) => setNewProjName(e.target.value)}
              />
            </div>
            {createProjOpen === "shared" && (
              <div className="space-y-2">
                <label className="text-xs font-medium">选择模板</label>
                <div className="grid grid-cols-2 gap-2">
                  {(templates.length > 0
                    ? templates
                    : [
                        {
                          key: "agile",
                          name: "敏捷研发",
                          description: "需求池 / 待办 / 开发中 / 测试 / 已发布",
                          columns: [],
                        },
                        {
                          key: "marketing",
                          name: "市场活动",
                          description: "创意构思 / 策划中 / 上线推广 / 已完成",
                          columns: [],
                        },
                        {
                          key: "content",
                          name: "内容排期",
                          description: "选题 / 撰写 / 审校 / 已发布",
                          columns: [],
                        },
                        {
                          key: "blank",
                          name: "空白自定义",
                          description: "待办 / 进行中 / 已完成",
                          columns: [],
                        },
                      ]
                  ).map((tpl) => (
                    <button
                      key={tpl.key}
                      type="button"
                      onClick={() => setNewProjTpl(tpl.key)}
                      className={cn(
                        "rounded-lg border p-2.5 text-left text-xs transition cursor-pointer",
                        newProjTpl === tpl.key
                          ? "border-primary bg-primary/5 ring-1 ring-primary"
                          : "hover:bg-muted/50",
                      )}
                    >
                      <div className="font-semibold">{tpl.name}</div>
                      <div className="mt-0.5 text-[11px] text-muted-foreground line-clamp-2">
                        {tpl.description}
                      </div>
                    </button>
                  ))}
                </div>
              </div>
            )}
            <DialogFooter>
              <Button
                type="button"
                variant="outline"
                onClick={() => setCreateProjOpen(null)}
              >
                取消
              </Button>
              <Button type="submit">创建并打开</Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      {/* Cross-space Drag Privacy Confirmation Dialog */}
      <Dialog open={Boolean(crossDrop)} onOpenChange={(v) => !v && setCrossDrop(null)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>确认跨空间迁移任务</DialogTitle>
            <DialogDescription>
              {crossDrop &&
              (crossDrop.fromKind === "inbox" || crossDrop.fromKind === "private")
                ? `确定将私人任务「${crossDrop.taskTitle}」移入团队看板「${crossDrop.toProjectName}」吗？项目内所有成员都将看到该任务。`
                : `将任务「${crossDrop?.taskTitle}」移回私人空间「${crossDrop?.toProjectName}」后，其他团队成员将失去访问权限，且原团队标签会被清除。`}
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="outline" onClick={() => setCrossDrop(null)}>
              取消
            </Button>
            <Button
              onClick={() => {
                if (!crossDrop) return;
                void executeCrossSpaceMove(
                  crossDrop.taskId,
                  crossDrop.taskVersion,
                  crossDrop.toProjectId,
                  crossDrop.toKind,
                );
                setCrossDrop(null);
              }}
            >
              确认迁移
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <TrashModal
        open={trashOpen}
        projectId={currentProjectId}
        onClose={() => setTrashOpen(false)}
        onRestored={() => window.location.reload()}
      />
    </div>
  );
}
