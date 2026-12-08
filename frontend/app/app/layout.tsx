import type { ReactNode } from "react";
import { redirect } from "next/navigation";
import type { BootstrapResp } from "@/lib/api.client";
import { ssrFetchJson } from "@/lib/ssr-fetch";
import { WorkspaceShell } from "@/components/WorkspaceShell";

export const dynamic = "force-dynamic";

export default async function AppLayout({
  children,
}: {
  children: ReactNode;
}) {
  const boot = await ssrFetchJson<BootstrapResp>("/bootstrap");
  if (!boot.ok || !boot.data) {
    redirect("/login");
  }
  return (
    <WorkspaceShell initialBootstrap={boot.data}>{children}</WorkspaceShell>
  );
}
