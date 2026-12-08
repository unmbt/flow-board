"use client";

import * as React from "react";
import { Avatar as AvatarPrimitive } from "radix-ui";
import { cn } from "@/lib/utils";

export function Avatar({
  className,
  ...props
}: React.ComponentProps<typeof AvatarPrimitive.Root>) {
  return (
    <AvatarPrimitive.Root
      data-slot="avatar"
      className={cn(
        "relative flex size-8 shrink-0 overflow-hidden rounded-full",
        className,
      )}
      {...props}
    />
  );
}

export function AvatarFallback({
  className,
  ...props
}: React.ComponentProps<typeof AvatarPrimitive.Fallback>) {
  return (
    <AvatarPrimitive.Fallback
      data-slot="avatar-fallback"
      className={cn(
        "bg-muted flex size-full items-center justify-center rounded-full text-xs font-semibold text-white",
        className,
      )}
      {...props}
    />
  );
}

export function UserAvatar({
  name,
  color = "#3B82F6",
  size = "sm",
  online = false,
  className,
}: {
  name: string;
  color?: string;
  size?: "sm" | "md";
  online?: boolean;
  className?: string;
}) {
  const initial = (name || "?").trim().slice(0, 1).toUpperCase();
  return (
    <span
      title={name}
      style={{ backgroundColor: color }}
      className={cn(
        "relative inline-flex shrink-0 items-center justify-center rounded-full font-semibold text-white select-none",
        size === "sm" ? "size-5 text-[10px]" : "size-7 text-xs",
        online && "ring-2 ring-emerald-500 ring-offset-1 ring-offset-background animate-pulse",
        className,
      )}
    >
      {initial}
    </span>
  );
}
