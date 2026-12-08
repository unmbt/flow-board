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

export const dynamic = "force-dynamic";

export default async function HomePage() {
  let health: { ok?: boolean; runtime?: string; version?: string } = {};
  try {
    const resp = await fetch("http://ciallo.internal/api/v1/health", {
      headers: { "cache-control": "no-store" },
    });
    if (resp.ok) {
      health = (await resp.json()) as {
        ok?: boolean;
        runtime?: string;
        version?: string;
      };
    }
  } catch {
    health = { ok: false, runtime: "unknown" };
  }

  return (
    <main className="flex min-h-screen items-center justify-center bg-gradient-to-br from-indigo-50/70 via-slate-50 to-slate-100 p-6">
      <Card
        className="w-full max-w-2xl border-border/80 bg-card/95 shadow-xl"
        data-app="flow-board"
        data-runtime={health.runtime || "unknown"}
      >
        <CardHeader className="space-y-3">
          <Badge variant="secondary" className="bg-accent text-accent-foreground">
            FlowBoard · 轻量级多用户待办与共享看板工作台
          </Badge>
          <CardTitle className="text-3xl font-bold tracking-tight">
            写便签般记录个人待办，用直观看板推进团队协作
          </CardTitle>
          <CardDescription className="text-base leading-relaxed">
            先记录后整理、公私同台自动聚焦「今日」、清单与看板同源实时切换。
          </CardDescription>
        </CardHeader>
        <CardContent className="flex flex-wrap gap-3 pt-2">
          <Button asChild size="lg">
            <a href="/login">登录工作台</a>
          </Button>
          <Button asChild variant="outline" size="lg">
            <a href="/register">注册新账号</a>
          </Button>
        </CardContent>
        <CardFooter className="mt-2 justify-between border-t pt-4 text-xs text-muted-foreground">
          <span>Backend Runtime: {health.runtime || "unknown"}</span>
          <span>Status: {health.ok ? "Ready" : "Unavailable"}</span>
        </CardFooter>
      </Card>
    </main>
  );
}
