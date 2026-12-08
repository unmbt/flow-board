"use client";

import * as React from "react";
import { useState } from "react";
import { Loader2, LogIn, UserPlus } from "lucide-react";
import { apiFetch } from "@/lib/http";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardFooter,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Input } from "@/components/ui/input";

function safeRedirectTarget(rawNext?: string): string {
  if (!rawNext || !rawNext.startsWith("/") || rawNext.startsWith("//")) {
    return "/app/today";
  }
  return rawNext;
}

export function LoginForm({ nextUrl }: { nextUrl?: string }) {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setSubmitting(true);
    try {
      const res = await apiFetch("/api/v1/auth/login", {
        method: "POST",
        body: JSON.stringify({ email, password }),
      });
      if (!res.ok) {
        setError(res.problem?.detail || "邮箱或密码错误");
        setSubmitting(false);
        return;
      }
      window.location.href = safeRedirectTarget(nextUrl);
    } catch {
      setError("网络请求失败，请稍后重试");
      setSubmitting(false);
    }
  }

  return (
    <Card className="w-full max-w-md border-border/80 bg-card/95 shadow-xl" data-page="login">
      <CardHeader className="space-y-2">
        <div className="flex items-center gap-2 text-primary font-semibold text-sm">
          <LogIn className="size-4" />
          <span>FlowBoard 工作台</span>
        </div>
        <CardTitle className="text-2xl font-bold tracking-tight">登录账号</CardTitle>
        <CardDescription>
          继续管理你的今日聚焦清单与团队共享看板
        </CardDescription>
      </CardHeader>
      <form onSubmit={handleSubmit}>
        <CardContent className="space-y-4">
          {error && (
            <div className="rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-2 text-xs text-destructive">
              {error}
            </div>
          )}
          <div className="space-y-1.5">
            <label className="text-xs font-medium text-foreground" htmlFor="login-email">
              邮箱
            </label>
            <Input
              id="login-email"
              type="email"
              required
              autoComplete="email"
              placeholder="name@example.com"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
            />
          </div>
          <div className="space-y-1.5">
            <label className="text-xs font-medium text-foreground" htmlFor="login-password">
              密码
            </label>
            <Input
              id="login-password"
              type="password"
              required
              autoComplete="current-password"
              placeholder="输入登录密码"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          </div>
        </CardContent>
        <CardFooter className="flex flex-col gap-3 pt-2">
          <Button type="submit" className="w-full" disabled={submitting}>
            {submitting && <Loader2 className="mr-2 size-4 animate-spin" />}
            登录进入工作台
          </Button>
          <p className="text-center text-xs text-muted-foreground">
            还没有账号？{" "}
            <a
              className="font-medium text-primary underline-offset-4 hover:underline"
              href={nextUrl ? `/register?next=${encodeURIComponent(nextUrl)}` : "/register"}
            >
              立即注册
            </a>
          </p>
        </CardFooter>
      </form>
    </Card>
  );
}

export function RegisterForm({ nextUrl }: { nextUrl?: string }) {
  const [displayName, setDisplayName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setSubmitting(true);
    try {
      const tz =
        typeof Intl !== "undefined"
          ? Intl.DateTimeFormat().resolvedOptions().timeZone
          : "Asia/Shanghai";
      const res = await apiFetch("/api/v1/auth/register", {
        method: "POST",
        body: JSON.stringify({
          display_name: displayName,
          email,
          password,
          timezone: tz || "Asia/Shanghai",
        }),
      });
      if (!res.ok) {
        setError(res.problem?.detail || "注册失败，请检查输入");
        setSubmitting(false);
        return;
      }
      window.location.href = safeRedirectTarget(nextUrl);
    } catch {
      setError("网络请求失败，请稍后重试");
      setSubmitting(false);
    }
  }

  return (
    <Card className="w-full max-w-md border-border/80 bg-card/95 shadow-xl" data-page="register">
      <CardHeader className="space-y-2">
        <div className="flex items-center gap-2 text-primary font-semibold text-sm">
          <UserPlus className="size-4" />
          <span>FlowBoard 新手引导</span>
        </div>
        <CardTitle className="text-2xl font-bold tracking-tight">创建你的空间</CardTitle>
        <CardDescription>
          注册即自动生成「个人收集箱」与示例团队看板，10 秒上手
        </CardDescription>
      </CardHeader>
      <form onSubmit={handleSubmit}>
        <CardContent className="space-y-4">
          {error && (
            <div className="rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-2 text-xs text-destructive">
              {error}
            </div>
          )}
          <div className="space-y-1.5">
            <label className="text-xs font-medium text-foreground" htmlFor="reg-name">
              昵称 / 姓名
            </label>
            <Input
              id="reg-name"
              type="text"
              required
              minLength={1}
              maxLength={60}
              placeholder="例如：张伟 / Alice"
              value={displayName}
              onChange={(e) => setDisplayName(e.target.value)}
            />
          </div>
          <div className="space-y-1.5">
            <label className="text-xs font-medium text-foreground" htmlFor="reg-email">
              邮箱
            </label>
            <Input
              id="reg-email"
              type="email"
              required
              autoComplete="email"
              placeholder="name@example.com"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
            />
          </div>
          <div className="space-y-1.5">
            <label className="text-xs font-medium text-foreground" htmlFor="reg-password">
              密码（至少 8 位）
            </label>
            <Input
              id="reg-password"
              type="password"
              required
              minLength={8}
              autoComplete="new-password"
              placeholder="至少 8 个字符"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          </div>
        </CardContent>
        <CardFooter className="flex flex-col gap-3 pt-2">
          <Button type="submit" className="w-full" disabled={submitting}>
            {submitting && <Loader2 className="mr-2 size-4 animate-spin" />}
            创建账号并进入
          </Button>
          <p className="text-center text-xs text-muted-foreground">
            已有账号？{" "}
            <a
              className="font-medium text-primary underline-offset-4 hover:underline"
              href={nextUrl ? `/login?next=${encodeURIComponent(nextUrl)}` : "/login"}
            >
              返回登录
            </a>
          </p>
        </CardFooter>
      </form>
    </Card>
  );
}
