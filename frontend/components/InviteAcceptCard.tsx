"use client";

import * as React from "react";
import { useState } from "react";
import { CheckCircle2, Clock, Loader2, ShieldAlert, Users } from "lucide-react";
import type { AcceptInviteResp, InvitePreviewResp } from "@/lib/api.client";
import { apiFetch } from "@/lib/http";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardFooter,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";

const ROLE_TEXT: Record<string, string> = {
  admin: "管理员",
  member: "协作者",
  viewer: "只读观察者",
};

export function InviteAcceptCard({
  token,
  preview,
  isAuthenticated,
}: {
  token: string;
  preview: InvitePreviewResp | null;
  isAuthenticated: boolean;
}) {
  const [loading, setLoading] = useState(false);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  if (!preview) {
    return (
      <Card className="w-full max-w-md shadow-xl">
        <CardHeader>
          <CardTitle className="flex items-center gap-2 text-destructive">
            <ShieldAlert className="size-5" />
            邀请链接无效
          </CardTitle>
          <CardDescription>该邀请不存在或关联项目已被删除。</CardDescription>
        </CardHeader>
        <CardFooter>
          <Button asChild variant="outline" className="w-full">
            <a href="/">返回首页</a>
          </Button>
        </CardFooter>
      </Card>
    );
  }

  async function handleAccept() {
    setLoading(true);
    setError(null);
    const res = await apiFetch<AcceptInviteResp>(
      `/api/v1/invites/${encodeURIComponent(token)}/accept`,
      { method: "POST" },
    );
    setLoading(false);
    if (!res.ok || !res.data) {
      setError(res.problem?.detail || "接受邀请失败");
      return;
    }
    if (res.data.status === "pending_approval") {
      setStatusMsg("入组申请已提交，等待项目管理员审批通过后即可查看看板。");
      return;
    }
    window.location.href = `/app/projects/${res.data.project_id}`;
  }

  const nextParam = encodeURIComponent(`/invite/${token}`);

  return (
    <Card className="w-full max-w-md border-border/80 bg-card/95 shadow-xl" data-page="invite-preview">
      <CardHeader className="space-y-3">
        <div className="flex items-center gap-2">
          <span
            className="inline-block size-3.5 rounded-full"
            style={{ backgroundColor: preview.project_color }}
          />
          <Badge variant="secondary">团队项目邀请</Badge>
        </div>
        <CardTitle className="text-2xl font-bold">{preview.project_name}</CardTitle>
        <CardDescription className="flex flex-wrap items-center gap-2">
          <Users className="size-4" />
          <span>邀请角色：{ROLE_TEXT[preview.preset_role] ?? preview.preset_role}</span>
          {preview.requires_approval && (
            <Badge variant="outline">需管理员审批</Badge>
          )}
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-3">
        {preview.expired && (
          <div className="flex items-center gap-2 rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-2.5 text-xs text-destructive">
            <Clock className="size-4 shrink-0" />
            <span>该邀请链接已过期或已被管理员撤销，请联系邀请人重新生成。</span>
          </div>
        )}
        {statusMsg && (
          <div className="flex items-center gap-2 rounded-lg border border-emerald-500/30 bg-emerald-50 px-3 py-2.5 text-xs text-emerald-800">
            <CheckCircle2 className="size-4 shrink-0" />
            <span>{statusMsg}</span>
          </div>
        )}
        {error && (
          <div className="rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-2 text-xs text-destructive">
            {error}
          </div>
        )}
      </CardContent>
      <CardFooter className="flex flex-col gap-2">
        {preview.expired ? (
          <Button asChild variant="outline" className="w-full">
            <a href="/app/today">返回工作台</a>
          </Button>
        ) : isAuthenticated ? (
          <Button
            className="w-full"
            disabled={loading || Boolean(statusMsg)}
            onClick={handleAccept}
          >
            {loading && <Loader2 className="mr-2 size-4 animate-spin" />}
            {preview.requires_approval ? "提交加入申请" : "加入项目看板"}
          </Button>
        ) : (
          <div className="flex w-full gap-2">
            <Button asChild className="flex-1">
              <a href={`/login?next=${nextParam}`}>登录后加入</a>
            </Button>
            <Button asChild variant="outline" className="flex-1">
              <a href={`/register?next=${nextParam}`}>注册并加入</a>
            </Button>
          </div>
        )}
      </CardFooter>
    </Card>
  );
}
