"use client";

import * as React from "react";
import { useCallback, useEffect, useRef, useState } from "react";
import {
  AlertTriangle,
  Calendar,
  CheckCircle2,
  Download,
  Loader2,
  Lock,
  MessageSquare,
  Paperclip,
  Plus,
  Send,
  Star,
  Trash2,
  X,
} from "lucide-react";
import type {
  EditLockDto,
  ProjectMemberDto,
  TagDto,
  TaskCardDto,
  TaskDetailResp,
} from "@/lib/api.client";
import { apiFetch } from "@/lib/http";
import { formatLocalDate } from "@/lib/quick-parse";
import { UserAvatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { NativeSelect } from "@/components/ui/select";
import { Separator } from "@/components/ui/separator";
import { NonBlockingRightDrawer } from "@/components/ui/sheet";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { cn } from "@/lib/utils";

function msToDateInput(msStr: string | null): string {
  if (!msStr) return "";
  const n = Number(msStr);
  if (!Number.isFinite(n) || n <= 0) return "";
  return formatLocalDate(new Date(n));
}

function dateInputToEndMs(val: string): string | null {
  if (!val) return null;
  const parts = val.split("-").map(Number);
  if (parts.length !== 3 || parts.some((x) => !Number.isFinite(x))) return null;
  return String(new Date(parts[0], parts[1] - 1, parts[2], 23, 59, 0).getTime());
}

export function TaskDetailDrawer({
  taskId,
  currentUserId,
  members = [],
  tags = [],
  canEdit = true,
  canComment = true,
  canDelete = false,
  onClose,
  onTaskUpdated,
  onTaskDeleted,
}: {
  taskId: string | null;
  currentUserId: string;
  members?: ProjectMemberDto[];
  tags?: TagDto[];
  canEdit?: boolean;
  canComment?: boolean;
  canDelete?: boolean;
  onClose: () => void;
  onTaskUpdated: (card: TaskCardDto) => void;
  onTaskDeleted: (taskId: string) => void;
}) {
  const [detail, setDetail] = useState<TaskDetailResp | null>(null);
  const [loading, setLoading] = useState(false);
  const [titleDraft, setTitleDraft] = useState("");
  const [descDraft, setDescDraft] = useState("");
  const [subtaskInput, setSubtaskInput] = useState("");
  const [commentInput, setCommentInput] = useState("");
  const [uploading, setUploading] = useState(false);
  const [bannerMsg, setBannerMsg] = useState<string | null>(null);
  const [heldByOther, setHeldByOther] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const lockRef = useRef<{ taskId: string; token: string } | null>(null);
  const renewTimerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  const releaseCurrentLock = useCallback(async () => {
    if (renewTimerRef.current) {
      clearInterval(renewTimerRef.current);
      renewTimerRef.current = null;
    }
    const active = lockRef.current;
    if (!active) return;
    lockRef.current = null;
    await apiFetch(`/api/v1/tasks/${active.taskId}/edit-lock/release`, {
      method: "POST",
      body: JSON.stringify({ lease_token: active.token }),
    });
  }, []);

  const loadDetail = useCallback(async (tid: string) => {
    setLoading(true);
    setBannerMsg(null);
    setHeldByOther(null);
    const res = await apiFetch<TaskDetailResp>(`/api/v1/tasks/${tid}`);
    setLoading(false);
    if (!res.ok || !res.data) {
      setBannerMsg(res.problem?.detail || "无法加载任务详情");
      return;
    }
    setDetail(res.data);
    setTitleDraft(res.data.task.title);
    setDescDraft(res.data.description_md);
    const lock = res.data.edit_lock;
    if (lock && lock.holder_user_id !== currentUserId) {
      setHeldByOther(`${lock.holder_name} 正在编辑此描述…`);
    }
  }, [currentUserId]);

  useEffect(() => {
    void releaseCurrentLock();
    if (taskId) {
      void loadDetail(taskId);
    } else {
      setDetail(null);
    }
    return () => {
      void releaseCurrentLock();
    };
  }, [taskId, loadDetail, releaseCurrentLock]);

  async function patchTask(payload: Record<string, unknown>) {
    if (!detail) return;
    setSaving(true);
    setBannerMsg(null);
    const body: Record<string, unknown> = {
      version: detail.task.version,
      ...payload,
    };
    if (lockRef.current && lockRef.current.taskId === detail.task.id) {
      body.lease_token = lockRef.current.token;
    }
    const res = await apiFetch<TaskCardDto>(`/api/v1/tasks/${detail.task.id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    });
    setSaving(false);
    if (!res.ok || !res.data) {
      if (res.status === 409) {
        setBannerMsg("检测到多人并发更新（版本冲突），已为您刷新最新内容");
        await loadDetail(detail.task.id);
      } else if (res.status === 423) {
        const holder =
          typeof res.problem?.holder_name === "string"
            ? `${res.problem.holder_name} 正在编辑此描述…`
            : res.problem?.detail || "描述正在被其他人编辑";
        setHeldByOther(holder);
        setBannerMsg(holder);
      } else {
        setBannerMsg(res.problem?.detail || "更新失败");
      }
      return;
    }
    onTaskUpdated(res.data);
    setDetail((prev) => (prev ? { ...prev, task: res.data! } : prev));
  }

  async function handleDescriptionFocus() {
    if (!detail || !canEdit) return;
    if (lockRef.current && lockRef.current.taskId === detail.task.id) return;
    const token =
      typeof crypto !== "undefined" && typeof crypto.randomUUID === "function"
        ? crypto.randomUUID()
        : `lock_${Date.now()}_${Math.random().toString(36).slice(2)}`;
    const res = await apiFetch<EditLockDto>(
      `/api/v1/tasks/${detail.task.id}/edit-lock/acquire`,
      {
        method: "POST",
        body: JSON.stringify({ lease_token: token }),
      },
    );
    if (!res.ok) {
      if (res.status === 423) {
        const msg =
          typeof res.problem?.holder_name === "string"
            ? `${res.problem.holder_name} 正在编辑此描述…`
            : res.problem?.detail || "其他成员正在编辑此描述…";
        setHeldByOther(msg);
      }
      return;
    }
    setHeldByOther(null);
    lockRef.current = { taskId: detail.task.id, token };
    const tid = detail.task.id;
    renewTimerRef.current = setInterval(() => {
      void apiFetch(`/api/v1/tasks/${tid}/edit-lock/renew`, {
        method: "POST",
        body: JSON.stringify({ lease_token: token }),
      });
    }, 15_000);
  }

  async function handleDescriptionBlur() {
    if (!detail) return;
    if (canEdit && descDraft !== detail.description_md) {
      await patchTask({ description_md: descDraft });
      setDetail((prev) =>
        prev ? { ...prev, description_md: descDraft } : prev,
      );
    }
    await releaseCurrentLock();
  }

  async function handleAddSubtask(e: React.FormEvent) {
    e.preventDefault();
    if (!detail || !subtaskInput.trim()) return;
    const res = await apiFetch(`/api/v1/tasks/${detail.task.id}/subtasks`, {
      method: "POST",
      body: JSON.stringify({ title: subtaskInput.trim() }),
    });
    if (res.ok) {
      setSubtaskInput("");
      await loadDetail(detail.task.id);
    }
  }

  async function handleToggleSubtask(subId: string, nextDone: boolean) {
    if (!detail) return;
    const res = await apiFetch(`/api/v1/subtasks/${subId}`, {
      method: "PATCH",
      body: JSON.stringify({ is_done: nextDone }),
    });
    if (res.ok) {
      await loadDetail(detail.task.id);
    }
  }

  async function handleDeleteSubtask(subId: string) {
    if (!detail) return;
    const res = await apiFetch(`/api/v1/subtasks/${subId}`, {
      method: "DELETE",
    });
    if (res.ok) {
      await loadDetail(detail.task.id);
    }
  }

  async function uploadFiles(files: FileList | File[]) {
    if (!detail) return;
    const arr = Array.from(files);
    if (arr.length === 0) return;
    setUploading(true);
    setBannerMsg(null);
    for (const file of arr) {
      const fd = new FormData();
      fd.append("file", file, file.name);
      const res = await apiFetch(`/api/v1/tasks/${detail.task.id}/attachments`, {
        method: "POST",
        body: fd,
      });
      if (!res.ok) {
        setBannerMsg(res.problem?.detail || `上传 ${file.name} 失败`);
      }
    }
    setUploading(false);
    await loadDetail(detail.task.id);
  }

  async function handlePostComment(e: React.FormEvent) {
    e.preventDefault();
    if (!detail || !commentInput.trim()) return;
    const text = commentInput.trim();
    const mentionedIds: string[] = [];
    for (const m of members) {
      if (text.includes(`@${m.display_name}`)) {
        mentionedIds.push(m.user_id);
      }
    }
    const res = await apiFetch(`/api/v1/tasks/${detail.task.id}/comments`, {
      method: "POST",
      body: JSON.stringify({
        body_md: text,
        mentioned_user_ids: mentionedIds,
      }),
    });
    if (res.ok) {
      setCommentInput("");
      await loadDetail(detail.task.id);
    } else {
      setBannerMsg(res.problem?.detail || "发表评论失败");
    }
  }

  const todayIso = formatLocalDate(new Date());

  return (
    <NonBlockingRightDrawer open={Boolean(taskId)} onClose={onClose}>
      <div className="flex items-center justify-between border-b px-4 py-3">
        <div className="flex items-center gap-2 text-xs text-muted-foreground">
          {detail && (
            <>
              <span
                className="size-2 rounded-full"
                style={{ backgroundColor: detail.task.project_color }}
              />
              <span className="font-medium text-foreground">
                {detail.task.project_name}
              </span>
              <span>/</span>
              <span>{detail.task.column_name}</span>
              <span className="text-[11px]">v{detail.task.version}</span>
            </>
          )}
        </div>
        <div className="flex items-center gap-1">
          {saving && <Loader2 className="size-3.5 animate-spin text-muted-foreground" />}
          {detail && canDelete && (
            <Button
              size="icon"
              variant="ghost"
              className="size-7 text-muted-foreground hover:text-destructive"
              title="删除任务（支持 5 秒撤销）"
              onClick={async () => {
                const tid = detail.task.id;
                const res = await apiFetch(`/api/v1/tasks/${tid}`, {
                  method: "DELETE",
                });
                if (res.ok) {
                  onTaskDeleted(tid);
                  onClose();
                } else {
                  setBannerMsg(res.problem?.detail || "删除失败");
                }
              }}
            >
              <Trash2 className="size-4" />
            </Button>
          )}
          <Button
            size="icon"
            variant="ghost"
            className="size-7"
            onClick={onClose}
            aria-label="关闭详情抽屉"
          >
            <X className="size-4" />
          </Button>
        </div>
      </div>

      {loading && !detail ? (
        <div className="flex flex-1 items-center justify-center text-sm text-muted-foreground">
          <Loader2 className="mr-2 size-4 animate-spin" />
          加载任务详情中…
        </div>
      ) : detail ? (
        <div className="flex-1 overflow-y-auto px-4 py-4 space-y-5">
          {bannerMsg && (
            <div className="flex items-center gap-2 rounded-lg border border-amber-300 bg-amber-50 px-3 py-2 text-xs text-amber-900">
              <AlertTriangle className="size-4 shrink-0" />
              <span>{bannerMsg}</span>
            </div>
          )}

          {/* Title + Complete */}
          <div className="flex items-start gap-2.5">
            <div className="pt-1.5">
              <Checkbox
                checked={Boolean(detail.task.completed_at_ms)}
                disabled={!canEdit}
                onCheckedChange={async (checked) => {
                  const res = await apiFetch<TaskCardDto>(
                    `/api/v1/tasks/${detail.task.id}/toggle-complete`,
                    {
                      method: "POST",
                      body: JSON.stringify({
                        completed: Boolean(checked),
                        version: detail.task.version,
                      }),
                    },
                  );
                  if (res.ok && res.data) {
                    onTaskUpdated(res.data);
                    await loadDetail(detail.task.id);
                  }
                }}
              />
            </div>
            <Input
              value={titleDraft}
              disabled={!canEdit}
              onChange={(e) => setTitleDraft(e.target.value)}
              onBlur={() => {
                if (
                  canEdit &&
                  titleDraft.trim() &&
                  titleDraft.trim() !== detail.task.title
                ) {
                  void patchTask({ title: titleDraft.trim() });
                }
              }}
              className="border-0 px-1 text-base font-semibold shadow-none focus-visible:ring-1"
            />
          </div>

          {/* Core Attributes Grid */}
          <div className="grid grid-cols-2 gap-3 rounded-lg border bg-muted/30 p-3 text-xs">
            <div className="space-y-1">
              <span className="text-muted-foreground">优先级</span>
              <NativeSelect
                disabled={!canEdit}
                value={String(detail.task.priority)}
                onChange={(e) =>
                  void patchTask({ priority: Number(e.target.value) })
                }
                className="h-7 w-full text-xs"
              >
                <option value="1">P1 紧急</option>
                <option value="2">P2 高</option>
                <option value="3">P3 中</option>
                <option value="4">P4 低</option>
              </NativeSelect>
            </div>

            <div className="space-y-1">
              <span className="text-muted-foreground">截止日期</span>
              <div className="flex items-center gap-1">
                <Calendar className="size-3.5 text-muted-foreground shrink-0" />
                <input
                  type="date"
                  disabled={!canEdit}
                  value={msToDateInput(detail.task.due_at_ms)}
                  onChange={(e) =>
                    void patchTask({
                      due_at_ms: dateInputToEndMs(e.target.value),
                    })
                  }
                  className="h-7 w-full rounded border bg-background px-2 text-xs"
                />
              </div>
            </div>

            <div className="col-span-2 flex flex-wrap items-center justify-between gap-2 pt-1">
              <Button
                size="sm"
                variant={
                  detail.task.planned_today_date === todayIso
                    ? "default"
                    : "outline"
                }
                disabled={!canEdit}
                className="h-7 text-xs"
                onClick={() =>
                  void patchTask({
                    planned_today_date:
                      detail.task.planned_today_date === todayIso
                        ? null
                        : todayIso,
                  })
                }
              >
                <Star className="mr-1 size-3" />
                {detail.task.planned_today_date === todayIso
                  ? "已加入「今日聚焦」"
                  : "加入「今日聚焦」"}
              </Button>
            </div>

            {members.length > 0 && (
              <div className="col-span-2 space-y-1.5">
                <span className="text-muted-foreground">负责人（点击切换）</span>
                <div className="flex flex-wrap gap-1.5">
                  {members.map((m) => {
                    const active = detail.task.assignees.some(
                      (a) => a.id === m.user_id,
                    );
                    return (
                      <button
                        key={m.user_id}
                        type="button"
                        disabled={!canEdit}
                        onClick={() => {
                          const cur = detail.task.assignees.map((a) => a.id);
                          const next = active
                            ? cur.filter((id) => id !== m.user_id)
                            : [...cur, m.user_id];
                          void patchTask({ assignee_ids: next });
                        }}
                        className={cn(
                          "inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-[11px] transition cursor-pointer",
                          active
                            ? "border-primary bg-primary/10 text-primary font-medium"
                            : "bg-background text-muted-foreground hover:bg-muted",
                        )}
                      >
                        <UserAvatar
                          name={m.display_name}
                          color={m.avatar_color}
                          size="sm"
                        />
                        <span>{m.display_name}</span>
                      </button>
                    );
                  })}
                </div>
              </div>
            )}

            {tags.length > 0 && (
              <div className="col-span-2 space-y-1.5">
                <span className="text-muted-foreground">标签</span>
                <div className="flex flex-wrap gap-1.5">
                  {tags.map((tg) => {
                    const active = detail.task.tags.some((t) => t.id === tg.id);
                    return (
                      <button
                        key={tg.id}
                        type="button"
                        disabled={!canEdit}
                        onClick={() => {
                          const cur = detail.task.tags.map((t) => t.id);
                          const next = active
                            ? cur.filter((id) => id !== tg.id)
                            : [...cur, tg.id];
                          void patchTask({ tag_ids: next });
                        }}
                        className={cn(
                          "rounded-md border px-2 py-0.5 text-[11px] transition cursor-pointer",
                          active
                            ? "font-medium ring-1 ring-primary"
                            : "opacity-65 hover:opacity-100",
                        )}
                        style={{
                          borderColor: `${tg.color}66`,
                          color: tg.color,
                          backgroundColor: `${tg.color}15`,
                        }}
                      >
                        #{tg.name}
                      </button>
                    );
                  })}
                </div>
              </div>
            )}
          </div>

          {/* Description with Edit-Lock Notice */}
          <div className="space-y-1.5">
            <div className="flex items-center justify-between">
              <span className="text-xs font-medium text-foreground">
                描述详情（Markdown）
              </span>
              {heldByOther && (
                <span className="inline-flex items-center gap-1 rounded-full bg-amber-100 px-2 py-0.5 text-[11px] font-medium text-amber-800">
                  <Lock className="size-3" />
                  {heldByOther}
                </span>
              )}
            </div>
            <Textarea
              rows={4}
              disabled={!canEdit || Boolean(heldByOther)}
              placeholder="补充任务背景、验收标准或链接（支持失焦自动保存与多人编辑锁保护）"
              value={descDraft}
              onFocus={() => void handleDescriptionFocus()}
              onBlur={() => void handleDescriptionBlur()}
              onPaste={(e) => {
                if (e.clipboardData.files.length > 0 && canComment) {
                  void uploadFiles(e.clipboardData.files);
                }
              }}
              onChange={(e) => setDescDraft(e.target.value)}
            />
          </div>

          {/* Subtasks */}
          <div className="space-y-2">
            <div className="flex items-center justify-between text-xs font-medium">
              <span>
                子任务检查项 ({detail.task.subtask_done}/{detail.task.subtask_total})
              </span>
            </div>
            <div className="space-y-1.5">
              {detail.subtasks.map((s) => (
                <div
                  key={s.id}
                  className="flex items-center justify-between gap-2 rounded-md border px-2.5 py-1.5 text-xs"
                >
                  <div className="flex items-center gap-2 min-w-0">
                    <Checkbox
                      checked={s.is_done}
                      disabled={!canEdit}
                      onCheckedChange={(c) =>
                        void handleToggleSubtask(s.id, Boolean(c))
                      }
                    />
                    <span
                      className={cn(
                        "truncate",
                        s.is_done && "line-through text-muted-foreground",
                      )}
                    >
                      {s.title}
                    </span>
                  </div>
                  {canEdit && (
                    <button
                      type="button"
                      className="text-muted-foreground hover:text-destructive cursor-pointer"
                      onClick={() => void handleDeleteSubtask(s.id)}
                    >
                      <X className="size-3.5" />
                    </button>
                  )}
                </div>
              ))}
              {canEdit && (
                <form onSubmit={handleAddSubtask} className="flex gap-1.5">
                  <Input
                    value={subtaskInput}
                    onChange={(e) => setSubtaskInput(e.target.value)}
                    placeholder="添加子任务…"
                    className="h-7 text-xs"
                  />
                  <Button type="submit" size="sm" variant="outline" className="h-7 px-2">
                    <Plus className="size-3.5" />
                  </Button>
                </form>
              )}
            </div>
          </div>

          {/* Attachments with Paste / Drop */}
          <div
            className="space-y-2 rounded-lg border border-dashed p-3"
            onDragOver={(e) => e.preventDefault()}
            onDrop={(e) => {
              e.preventDefault();
              if (e.dataTransfer.files.length > 0 && canComment) {
                void uploadFiles(e.dataTransfer.files);
              }
            }}
          >
            <div className="flex items-center justify-between">
              <span className="inline-flex items-center gap-1.5 text-xs font-medium">
                <Paperclip className="size-3.5" />
                附件 ({detail.attachments.length}) · 拖拽或粘贴上传 (≤10MB)
              </span>
              {canComment && (
                <>
                  <input
                    ref={fileInputRef}
                    type="file"
                    multiple
                    className="hidden"
                    onChange={(e) => {
                      if (e.target.files) void uploadFiles(e.target.files);
                    }}
                  />
                  <Button
                    type="button"
                    size="sm"
                    variant="outline"
                    className="h-7 text-xs"
                    disabled={uploading}
                    onClick={() => fileInputRef.current?.click()}
                  >
                    {uploading ? "上传中…" : "选择文件"}
                  </Button>
                </>
              )}
            </div>
            {detail.attachments.length > 0 && (
              <div className="space-y-1">
                {detail.attachments.map((att) => (
                  <div
                    key={att.id}
                    className="flex items-center justify-between gap-2 rounded bg-muted/50 px-2.5 py-1.5 text-xs"
                  >
                    <span className="truncate font-medium">{att.file_name}</span>
                    <div className="flex items-center gap-2 shrink-0">
                      <a
                        href={`/api/v1/attachments/${att.id}/download`}
                        className="inline-flex items-center gap-1 text-primary hover:underline"
                      >
                        <Download className="size-3.5" />
                        下载
                      </a>
                      {(canDelete || att.uploader_id === currentUserId) && (
                        <button
                          type="button"
                          className="text-muted-foreground hover:text-destructive cursor-pointer"
                          onClick={async () => {
                            const r = await apiFetch(
                              `/api/v1/attachments/${att.id}`,
                              { method: "DELETE" },
                            );
                            if (r.ok) await loadDetail(detail.task.id);
                          }}
                        >
                          <Trash2 className="size-3.5" />
                        </button>
                      )}
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>

          <Separator />

          {/* Comments & Activity Tabs */}
          <Tabs defaultValue="comments">
            <TabsList>
              <TabsTrigger value="comments">
                <MessageSquare className="size-3.5" />
                评论 ({detail.comments.length})
              </TabsTrigger>
              <TabsTrigger value="activity">
                <CheckCircle2 className="size-3.5" />
                操作动态 ({detail.activities.length})
              </TabsTrigger>
            </TabsList>

            <TabsContent value="comments" className="mt-3 space-y-3">
              {detail.comments.map((c) => (
                <div key={c.id} className="rounded-lg border bg-muted/20 p-2.5 text-xs space-y-1">
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-1.5 font-medium">
                      <UserAvatar
                        name={c.author_name}
                        color={c.author_avatar_color}
                        size="sm"
                      />
                      <span>{c.author_name}</span>
                    </div>
                    <span className="text-[10px] text-muted-foreground">
                      {new Date(Number(c.created_at_ms)).toLocaleString()}
                    </span>
                  </div>
                  <p className="whitespace-pre-wrap text-foreground/90 pl-6">
                    {c.body_md}
                  </p>
                </div>
              ))}

              {canComment && (
                <form onSubmit={handlePostComment} className="flex gap-1.5">
                  <Input
                    value={commentInput}
                    onChange={(e) => setCommentInput(e.target.value)}
                    placeholder="发表评论（可用 @成员名 提醒）…"
                    className="h-8 text-xs"
                  />
                  <Button type="submit" size="sm" className="h-8 px-3">
                    <Send className="size-3.5" />
                  </Button>
                </form>
              )}
            </TabsContent>

            <TabsContent value="activity" className="mt-3 space-y-2">
              {detail.activities.map((a) => (
                <div
                  key={a.id}
                  className="flex items-center justify-between text-[11px] text-muted-foreground border-b pb-1.5"
                >
                  <span>
                    <strong className="text-foreground">{a.actor_name}</strong> ·{" "}
                    <Badge variant="outline" className="text-[10px] py-0">
                      {a.action}
                    </Badge>
                  </span>
                  <span>{new Date(Number(a.created_at_ms)).toLocaleString()}</span>
                </div>
              ))}
            </TabsContent>
          </Tabs>
        </div>
      ) : null}
    </NonBlockingRightDrawer>
  );
}
