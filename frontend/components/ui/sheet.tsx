"use client";

import * as React from "react";
import { Dialog as DialogPrimitive } from "radix-ui";
import { XIcon } from "lucide-react";
import { cn } from "@/lib/utils";

export const Sheet = DialogPrimitive.Root;
export const SheetTrigger = DialogPrimitive.Trigger;
export const SheetClose = DialogPrimitive.Close;
export const SheetPortal = DialogPrimitive.Portal;

export function SheetContent({
  className,
  children,
  side = "right",
  showOverlay = true,
  ...props
}: React.ComponentProps<typeof DialogPrimitive.Content> & {
  side?: "right" | "left";
  showOverlay?: boolean;
}) {
  return (
    <SheetPortal>
      {showOverlay && (
        <DialogPrimitive.Overlay className="fixed inset-0 z-40 bg-slate-950/35 backdrop-blur-[1px]" />
      )}
      <DialogPrimitive.Content
        data-slot="sheet-content"
        className={cn(
          "bg-background fixed z-40 flex flex-col shadow-2xl transition ease-in-out duration-200",
          side === "right" &&
            "inset-y-0 right-0 h-full w-full border-l sm:w-[440px] lg:w-[36%]",
          side === "left" && "inset-y-0 left-0 h-full w-72 border-r",
          className,
        )}
        {...props}
      >
        {children}
      </DialogPrimitive.Content>
    </SheetPortal>
  );
}

/**
 * Non-blocking right detail drawer matching FlowBoard PRD §3.1:
 * allows clicking other task cards on the left board to smoothly switch context.
 */
export function NonBlockingRightDrawer({
  open,
  onClose,
  className,
  children,
}: {
  open: boolean;
  onClose: () => void;
  className?: string;
  children: React.ReactNode;
}) {
  if (!open) return null;
  return (
    <aside
      data-slot="detail-drawer"
      className={cn(
        "fixed inset-y-0 right-0 z-30 flex w-full flex-col border-l bg-background shadow-2xl sm:w-[440px] lg:w-[35%] lg:min-w-[380px] lg:max-w-[560px]",
        className,
      )}
    >
      <button
        type="button"
        onClick={onClose}
        aria-label="关闭抽屉"
        className="sr-only"
      >
        关闭
      </button>
      {children}
    </aside>
  );
}

export function DrawerCloseButton({ onClick }: { onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label="关闭抽屉"
      className="rounded-md p-1.5 text-muted-foreground hover:bg-muted hover:text-foreground cursor-pointer"
    >
      <XIcon className="size-4" />
    </button>
  );
}
