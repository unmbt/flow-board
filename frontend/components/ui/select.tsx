import * as React from "react";
import { cn } from "@/lib/utils";

export function NativeSelect({
  className,
  children,
  ...props
}: React.ComponentProps<"select">) {
  return (
    <select
      data-slot="select"
      className={cn(
        "border-input bg-background focus-visible:border-ring focus-visible:ring-ring/50 h-8 rounded-md border px-2.5 text-sm shadow-xs outline-none focus-visible:ring-[3px] cursor-pointer",
        className,
      )}
      {...props}
    >
      {children}
    </select>
  );
}
