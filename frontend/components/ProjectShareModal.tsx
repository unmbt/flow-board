"use client";

import * as React from "react";
import { useCallback, useEffect, useState } from "react";
import {
  AlertTriangle,
  Check,
  Copy,
  Link2,
  Loader2,
  Shield,
  UserMinus,
  UserPlus,
  X,
} from "lucide-react";
import type {
  InviteDto,
  ProjectMemberDto,
  ProjectMembersResp,
} from "@/lib/api.client";
import { apiFetch } from "@/lib/http";
import { UserAvatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { NativeSelect } from "@/components/ui/select";

export function ProjectShareModal({
  open,
  projectId,
  projectName,
  myRole,
  currentUserId,
  onClose,
  onMembersChanged,
}: {
  open: boolean;
  projectId: string;
  projectName: string;
  myRole: string;
  currentUserId: string;
  onClose: () => void;
  onMembersChanged: () => void;
}) {
  const [data, setData] = useState<ProjectMembersResp | null>(null);
  const [loading, setLoading] = useState(false);
  const [presetRole, setPresetRole] = useState("member");
  const [inviteKind, setInviteKind] = useState<"link" | "email">("link");
  const [targetEmail, setTargetEmail] = useState("");
  const [requiresApproval, setRequiresApproval] = useState(false);
  const [copiedId, setCopiedId] = useState<string | null>(null);
  const [errMsg, setErrMsg] = useState<string | null>(null);

  // Handover 409 dialog state
  const [handoverTarget, setHandoverTarget] = useState<{
    member: ProjectMemberDto;
    activeCount: number;
  } | null>(null);
  const [reassignUid, setReassignUid] = useState("");
  const [handoverMode, setHandoverMode] = useState<"reassign" | "unassign">(
    "reassign",
  );

  const canManage = myRole === "owner" || myRole === "admin";

  const load = useCallback(async () => {
    setLoading(true);
    setErrMsg(null);
    const res = await apiFetch<ProjectMembersResp>(
      `/api/v1/projects/${projectId}/members`,
    );
    setLoading(false);
    if (res.ok && res.data) {
      setData(res.data);
    } else {
      setErrMsg(res.problem?.detail || "加载成员信息失败");
    }
  }, [projectId]);

  useEffect(() => {
    if (open) {
      void load();
    }
  }, [open, load]);

  async function handleCreateInvite(e: React.FormEvent) {
    e.preventDefault();
    setErrMsg(null);
    const res = await apiFetch<InviteDto>(
      `/api/v1/projects/${projectId}/invites`,
      {
        method: "POST",
        body: JSON.stringify({
          kind: inviteKind,
          target_email: inviteKind === "email" ? targetEmail.trim() : undefined,
          preset_role: presetRole,
          requires_approval: requiresApproval,
        }),
      },
    );
    if (!res.ok) {
      setErrMsg(res.problem?.detail || "生成邀请失败");
      return;
    }
    setTargetEmail("");
    await load();
  }

  async function handleRemoveMember(
    member: ProjectMemberDto,
    mode?: "reassign" | "unassign",
    targetUid?: string,
  ) {
    setErrMsg(null);
    const qs = mode
      ? `?handover_mode=${mode}${targetUid ? `&reassign_to_user_id=${encodeURIComponent(targetUid)}` : ""}`
      : "";
    const res = await apiFetch(
      `/api/v1/projects/${projectId}/members/${member.user_id}${qs}`,
      { method: "DELETE" },
    );
    if (res.status === 409 && !mode) {
      const activeCount =
        typeof res.problem?.active_task_count === "number"
          ? res.problem.active_task_count
          : 1;
      const fallbackOther =
        data?.members.find((m) => m.user_id !== member.user_id)?.user_id ?? "";
      setReassignUid(fallbackOther);
      setHandoverMode(fallbackOther ? "reassign" : "unassign");
      setHandoverTarget({ member, activeCount });
      return;
    }
    if (!res.ok) {
      setErrMsg(res.problem?.detail || "移除成员失败");
      return;
    }
    setHandoverTarget(null);
    await load();
    onMembersChanged();
  }

  return (
    <>
      <Dialog open={open} onOpenChange={(v) => !v && onClose()}>
        <DialogContent className="max-h-[85vh] overflow-y-auto sm:max-w-xl">
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2">
              <Shield className="size-5 text-primary" />
              成员与权限 · {projectName}
            </DialogTitle>
            <DialogDescription>
              支持 Owner / Admin / Member / Viewer 四级角色控制、邀请审批与离组任务交接
            </DialogDescription>
          </DialogHeader>

          {errMsg && (
            <div className="rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-2 text-xs text-destructive">
              {errMsg}
            </div>
          )}

          {canManage && (
            <form
              onSubmit={handleCreateInvite}
              className="space-y-3 rounded-lg border bg-muted/30 p-3"
            >
              <div className="text-xs font-semibold flex items-center gap-1.5">
                <UserPlus className="size-3.5" />
                邀请新成员
              </div>
              <div className="grid grid-cols-2 gap-2">
                <NativeSelect
                  value={inviteKind}
                  onChange={(e) =>
                    setInviteKind(e.target.value as "link" | "email")
                  }
                  className="h-8 w-full text-xs"
                >
                  <option value="link">公开/分享链接邀请</option>
                  <option value="email">指定邮箱定向邀请</option>
                </NativeSelect>
                <NativeSelect
                  value={presetRole}
                  onChange={(e) => setPresetRole(e.target.value)}
                  className="h-8 w-full text-xs"
                >
                  <option value="admin">Admin（管理员）</option>
                  <option value="member">Member（协作者）</option>
                  <option value="viewer">Viewer（只读）</option>
                </NativeSelect>
              </div>
              {inviteKind === "email" && (
                <Input
                  type="email"
                  required
                  placeholder="输入对方注册邮箱"
                  value={targetEmail}
                  onChange={(e) => setTargetEmail(e.target.value)}
                  className="h-8 text-xs"
                />
              )}
              <div className="flex items-center justify-between">
                <label className="flex items-center gap-2 text-xs cursor-pointer">
                  <Checkbox
                    checked={requiresApproval}
                    onCheckedChange={(v) => setRequiresApproval(Boolean(v))}
                  />
                  <span>加入前需管理员审批</span>
                </label>
                <Button type="submit" size="sm" className="h-7 text-xs">
                  生成邀请
                </Button>
              </div>
            </form>
          )}

          {loading && !data ? (
            <div className="flex items-center justify-center py-6 text-xs text-muted-foreground">
              <Loader2 className="mr-2 size-4 animate-spin" />
              加载成员列表…
            </div>
          ) : data ? (
            <div className="space-y-4">
              {/* Pending Join Requests */}
              {canManage && data.join_requests.length > 0 && (
                <div className="space-y-2">
                  <div className="text-xs font-semibold text-amber-700">
                    待审批入组申请 ({data.join_requests.length})
                  </div>
                  {data.join_requests.map((jr) => (
                    <div
                      key={jr.id}
                      className="flex items-center justify-between rounded-md border border-amber-200 bg-amber-50/60 px-3 py-2 text-xs"
                    >
                      <div>
                        <span className="font-medium">{jr.display_name}</span>{" "}
                        <span className="text-muted-foreground">({jr.email})</span>
                      </div>
                      <div className="flex gap-1.5">
                        <Button
                          size="sm"
                          className="h-6 px-2 text-[11px]"
                          onClick={async () => {
                            await apiFetch(
                              `/api/v1/projects/${projectId}/join-requests/${jr.id}/review`,
                              {
                                method: "POST",
                                body: JSON.stringify({ approve: true }),
                              },
                            );
                            await load();
                            onMembersChanged();
                          }}
                        >
                          通过
                        </Button>
                        <Button
                          size="sm"
                          variant="outline"
                          className="h-6 px-2 text-[11px]"
                          onClick={async () => {
                            await apiFetch(
                              `/api/v1/projects/${projectId}/join-requests/${jr.id}/review`,
                              {
                                method: "POST",
                                body: JSON.stringify({ approve: false }),
                              },
                            );
                            await load();
                          }}
                        >
                          拒绝
                        </Button>
                      </div>
                    </div>
                  ))}
                </div>
              )}

              {/* Active Invites */}
              {canManage && data.invites.length > 0 && (
                <div className="space-y-1.5">
                  <div className="text-xs font-semibold">有效邀请链接</div>
                  {data.invites.map((inv) => {
                    const sharePath =
                      typeof window !== "undefined"
                        ? `${window.location.origin}/invite/${inv.token}`
                        : `/invite/${inv.token}`;
                    return (
                      <div
                        key={inv.id}
                        className="flex items-center justify-between rounded-md border px-2.5 py-1.5 text-xs"
                      >
                        <div className="flex items-center gap-2 truncate">
                          <Link2 className="size-3.5 text-muted-foreground shrink-0" />
                          <span className="truncate font-mono text-[11px]">
                            /invite/{inv.token.slice(0, 18)}…
                          </span>
                          <Badge variant="outline" className="text-[10px]">
                            {inv.preset_role}
                          </Badge>
                          {inv.requires_approval && (
                            <Badge variant="secondary" className="text-[10px]">
                              需审批
                            </Badge>
                          )}
                        </div>
                        <div className="flex items-center gap-1 shrink-0">
                          <Button
                            size="sm"
                            variant="ghost"
                            className="h-6 px-2 text-[11px]"
                            onClick={() => {
                              void navigator.clipboard?.writeText(sharePath);
                              setCopiedId(inv.id);
                              setTimeout(() => setCopiedId(null), 1500);
                            }}
                          >
                            {copiedId === inv.id ? (
                              <Check className="size-3 text-emerald-600" />
                            ) : (
                              <Copy className="size-3" />
                            )}
                          </Button>
                          <Button
                            size="sm"
                            variant="ghost"
                            className="h-6 px-1.5 text-muted-foreground hover:text-destructive"
                            onClick={async () => {
                              await apiFetch(
                                `/api/v1/projects/${projectId}/invites/${inv.id}`,
                                { method: "DELETE" },
                              );
                              await load();
                            }}
                          >
                            <X className="size-3.5" />
                          </Button>
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}

              {/* Members List */}
              <div className="space-y-1.5">
                <div className="text-xs font-semibold">
                  项目成员 ({data.members.length})
                </div>
                {data.members.map((m) => (
                  <div
                    key={m.user_id}
                    className="flex items-center justify-between rounded-md border px-3 py-2 text-xs"
                  >
                    <div className="flex items-center gap-2 min-w-0">
                      <UserAvatar
                        name={m.display_name}
                        color={m.avatar_color}
                        size="sm"
                      />
                      <div className="truncate">
                        <div className="font-medium truncate">
                          {m.display_name}
                          {m.user_id === currentUserId && " (我)"}
                        </div>
                        <div className="text-[11px] text-muted-foreground truncate">
                          {m.email}
                        </div>
                      </div>
                    </div>
                    <div className="flex items-center gap-2 shrink-0">
                      {m.role === "owner" || !canManage ? (
                        <Badge variant="secondary" className="capitalize">
                          {m.role}
                        </Badge>
                      ) : (
                        <NativeSelect
                          value={m.role}
                          onChange={async (e) => {
                            const role = e.target.value;
                            const r = await apiFetch(
                              `/api/v1/projects/${projectId}/members/${m.user_id}`,
                              {
                                method: "PATCH",
                                body: JSON.stringify({ role }),
                              },
                            );
                            if (!r.ok) {
                              setErrMsg(r.problem?.detail || "修改角色失败");
                            } else {
                              await load();
                              onMembersChanged();
                            }
                          }}
                          className="h-7 w-24 text-xs"
                        >
                          <option value="admin">admin</option>
                          <option value="member">member</option>
                          <option value="viewer">viewer</option>
                        </NativeSelect>
                      )}
                      {m.role !== "owner" &&
                        (canManage || m.user_id === currentUserId) && (
                          <Button
                            size="icon"
                            variant="ghost"
                            className="size-7 text-muted-foreground hover:text-destructive"
                            title={
                              m.user_id === currentUserId
                                ? "退出项目"
                                : "移除成员"
                            }
                            onClick={() => void handleRemoveMember(m)}
                          >
                            <UserMinus className="size-3.5" />
                          </Button>
                        )}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          ) : null}
        </DialogContent>
      </Dialog>

      {/* Offboarding Handover Dialog on 409 MEMBER_HAS_ACTIVE_TASKS */}
      <Dialog
        open={Boolean(handoverTarget)}
        onOpenChange={(v) => !v && setHandoverTarget(null)}
      >
        <DialogContent>
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2">
              <AlertTriangle className="size-5 text-amber-500" />
              成员名下仍有未完成任务
            </DialogTitle>
            <DialogDescription>
              {handoverTarget?.member.display_name} 名下仍有{" "}
              {handoverTarget?.activeCount} 个未完成任务。移出前请选择工作交接方式：
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-3 py-2 text-xs">
            <NativeSelect
              value={handoverMode}
              onChange={(e) =>
                setHandoverMode(e.target.value as "reassign" | "unassign")
              }
              className="w-full text-xs"
            >
              <option value="reassign">批量转交给项目其他成员</option>
              <option value="unassign">解除指派并置为「未分配」</option>
            </NativeSelect>
            {handoverMode === "reassign" && data && (
              <NativeSelect
                value={reassignUid}
                onChange={(e) => setReassignUid(e.target.value)}
                className="w-full text-xs"
              >
                {data.members
                  .filter((m) => m.user_id !== handoverTarget?.member.user_id)
                  .map((m) => (
                    <option key={m.user_id} value={m.user_id}>
                      {m.display_name} ({m.role})
                    </option>
                  ))}
              </NativeSelect>
            )}
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setHandoverTarget(null)}>
              取消
            </Button>
            <Button
              variant="destructive"
              onClick={() => {
                if (!handoverTarget) return;
                void handleRemoveMember(
                  handoverTarget.member,
                  handoverMode,
                  handoverMode === "reassign" ? reassignUid : undefined,
                );
              }}
            >
              确认交接并移出
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}
