"use client";

import * as React from "react";
import { useMemo, useRef, useState } from "react";
import { CornerDownLeft, Plus } from "lucide-react";
import {
  parseQuickTaskInput,
  tokenSpanKey,
  type QuickParseMember,
  type QuickParseResult,
  type QuickParseTag,
} from "@/lib/quick-parse";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";

export interface InlineTaskCreatorProps {
  placeholder?: string;
  members?: QuickParseMember[];
  tags?: QuickParseTag[];
  autoFocus?: boolean;
  compact?: boolean;
  onCreate: (parsed: QuickParseResult) => Promise<boolean>;
}

export function InlineTaskCreator({
  placeholder = "输入任务标题，支持 今天 @成员 #标签 !1（回车连录）",
  members = [],
  tags = [],
  autoFocus = false,
  compact = false,
  onCreate,
}: InlineTaskCreatorProps) {
  const [raw, setRaw] = useState("");
  const [ignoredSpans, setIgnoredSpans] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const inputRef = useRef<HTMLInputElement | null>(null);

  const ignoredSet = useMemo(() => new Set(ignoredSpans), [ignoredSpans]);

  const parsed = useMemo(
    () =>
      parseQuickTaskInput(raw, {
        members,
        tags,
        ignoredSpans: ignoredSet,
      }),
    [raw, members, tags, ignoredSet],
  );

  async function submit() {
    const title = parsed.cleanTitle.trim();
    if (!title || busy) return;
    setBusy(true);
    const ok = await onCreate(parsed);
    setBusy(false);
    if (ok) {
      setRaw("");
      setIgnoredSpans([]);
      inputRef.current?.focus();
    }
  }

  function handleKeyDown(e: React.KeyboardEvent<HTMLInputElement>) {
    if (e.key === "Enter") {
      e.preventDefault();
      void submit();
      return;
    }
    if (e.key === "Backspace" && parsed.tokens.length > 0) {
      const selStart = e.currentTarget.selectionStart ?? raw.length;
      const selEnd = e.currentTarget.selectionEnd ?? raw.length;
      if (selStart === selEnd && selStart === raw.length) {
        const lastToken = parsed.tokens[parsed.tokens.length - 1];
        const key = tokenSpanKey(lastToken);
        if (!ignoredSet.has(key) && raw.trimEnd().endsWith(lastToken.raw)) {
          e.preventDefault();
          setIgnoredSpans((prev) => [...prev, key]);
        }
      }
    }
  }

  return (
    <div className={cn("space-y-1.5", compact ? "" : "rounded-lg border bg-card p-2 shadow-xs")}>
      <div className="flex items-center gap-1.5">
        <Plus className="size-4 shrink-0 text-muted-foreground" />
        <Input
          ref={inputRef}
          autoFocus={autoFocus}
          value={raw}
          disabled={busy}
          onChange={(e) => {
            setRaw(e.target.value);
            if (!e.target.value) setIgnoredSpans([]);
          }}
          onKeyDown={handleKeyDown}
          placeholder={placeholder}
          className={cn(
            "border-0 bg-transparent px-1 shadow-none focus-visible:ring-0",
            compact ? "h-7 text-xs" : "h-8 text-sm",
          )}
        />
        {raw.trim().length > 0 && (
          <button
            type="button"
            disabled={busy}
            onClick={() => void submit()}
            className="inline-flex shrink-0 items-center gap-1 rounded bg-primary px-2 py-1 text-[11px] font-medium text-primary-foreground hover:bg-primary/90 cursor-pointer"
          >
            <span>添加</span>
            <CornerDownLeft className="size-3" />
          </button>
        )}
      </div>
      {parsed.tokens.length > 0 && (
        <div className="flex flex-wrap items-center gap-1 pl-5">
          {parsed.tokens.map((tok) => (
            <Badge
              key={tokenSpanKey(tok)}
              variant="secondary"
              className={cn(
                "text-[10px] px-1.5 py-0 cursor-pointer",
                tok.kind === "priority" && "bg-rose-100 text-rose-700",
                tok.kind === "date" && "bg-indigo-100 text-indigo-700",
                tok.kind === "assignee" && "bg-emerald-100 text-emerald-700",
                tok.kind === "tag" && "bg-amber-100 text-amber-800",
              )}
              title="点击或按退格还原为普通文本"
              onClick={() =>
                setIgnoredSpans((prev) => [...prev, tokenSpanKey(tok)])
              }
            >
              {tok.label}
            </Badge>
          ))}
        </div>
      )}
    </div>
  );
}
