export type ParsedTokenKind = "date" | "priority" | "assignee" | "tag";

export interface ParsedToken {
  kind: ParsedTokenKind;
  raw: string;
  label: string;
  startIndex: number;
  endIndex: number;
  value: string;
}

export interface QuickParseMember {
  id: string;
  display_name: string;
  email?: string;
}

export interface QuickParseTag {
  id: string;
  name: string;
  color: string;
}

export interface QuickParseResult {
  cleanTitle: string;
  dueAtMs: string | undefined;
  plannedTodayDate: string | undefined;
  priority: number | undefined;
  assigneeIds: string[];
  tagIds: string[];
  tokens: ParsedToken[];
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

export function formatLocalDate(d: Date): string {
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

function endOfDayMs(year: number, monthIndex: number, day: number): string {
  const dt = new Date(year, monthIndex, day, 23, 59, 0, 0);
  return String(dt.getTime());
}

const WEEKDAY_MAP: Record<string, number> = {
  "一": 1,
  "二": 2,
  "三": 3,
  "四": 4,
  "五": 5,
  "六": 6,
  "日": 0,
  "天": 0,
};

function parseDateWord(
  word: string,
  now: Date,
): { label: string; dueAtMs: string; plannedTodayDate?: string } | null {
  if (word === "今天") {
    const iso = formatLocalDate(now);
    return {
      label: "今天",
      dueAtMs: endOfDayMs(now.getFullYear(), now.getMonth(), now.getDate()),
      plannedTodayDate: iso,
    };
  }
  if (word === "明天") {
    const dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
    return {
      label: "明天",
      dueAtMs: endOfDayMs(dt.getFullYear(), dt.getMonth(), dt.getDate()),
    };
  }
  if (word === "后天") {
    const dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 2);
    return {
      label: "后天",
      dueAtMs: endOfDayMs(dt.getFullYear(), dt.getMonth(), dt.getDate()),
    };
  }
  const nextWeekMatch = /^下周([一二三四五六日天])$/.exec(word);
  if (nextWeekMatch) {
    const targetDow = WEEKDAY_MAP[nextWeekMatch[1]];
    const currentDow = now.getDay(); // 0 (Sun) .. 6 (Sat)
    const normalizedCur = currentDow === 0 ? 7 : currentDow;
    const normalizedTarget = targetDow === 0 ? 7 : targetDow;
    const daysToNextMonday = 8 - normalizedCur;
    const deltaDays = daysToNextMonday + (normalizedTarget - 1);
    const dt = new Date(
      now.getFullYear(),
      now.getMonth(),
      now.getDate() + deltaDays,
    );
    return {
      label: word,
      dueAtMs: endOfDayMs(dt.getFullYear(), dt.getMonth(), dt.getDate()),
    };
  }
  const fullIso = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(word);
  if (fullIso) {
    const y = Number(fullIso[1]);
    const m = Number(fullIso[2]);
    const d = Number(fullIso[3]);
    if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      return {
        label: `${y}-${pad2(m)}-${pad2(d)}`,
        dueAtMs: endOfDayMs(y, m - 1, d),
      };
    }
  }
  const shortMd = /^(\d{1,2})-(\d{1,2})$/.exec(word);
  if (shortMd) {
    const m = Number(shortMd[1]);
    const d = Number(shortMd[2]);
    if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      const y = now.getFullYear();
      return {
        label: `${pad2(m)}-${pad2(d)}`,
        dueAtMs: endOfDayMs(y, m - 1, d),
      };
    }
  }
  return null;
}

const PRIORITY_LABELS: Record<number, string> = {
  1: "P1 紧急",
  2: "P2 高",
  3: "P3 中",
  4: "P4 低",
};

export function parseQuickTaskInput(
  rawInput: string,
  options: {
    members?: QuickParseMember[];
    tags?: QuickParseTag[];
    now?: Date;
    ignoredSpans?: ReadonlySet<string>;
  } = {},
): QuickParseResult {
  const now = options.now ?? new Date();
  const members = options.members ?? [];
  const tags = options.tags ?? [];
  const ignored = options.ignoredSpans ?? new Set<string>();

  const tokens: ParsedToken[] = [];
  let dueAtMs: string | undefined;
  let plannedTodayDate: string | undefined;
  let priority: number | undefined;
  const assigneeIds: string[] = [];
  const tagIds: string[] = [];

  const titleSegments: Array<{ start: number; end: number; strip: boolean }> = [];
  const wordRegex = /\S+/g;
  let m: RegExpExecArray | null;
  while ((m = wordRegex.exec(rawInput)) !== null) {
    const word = m[0];
    const startIndex = m.index;
    const endIndex = startIndex + word.length;
    const spanKey = `${startIndex}:${word}`;

    if (ignored.has(spanKey)) {
      titleSegments.push({ start: startIndex, end: endIndex, strip: false });
      continue;
    }

    const prioMatch = /^!([1-4])$/.exec(word);
    if (prioMatch) {
      const p = Number(prioMatch[1]);
      priority = p;
      tokens.push({
        kind: "priority",
        raw: word,
        label: PRIORITY_LABELS[p] ?? `P${p}`,
        startIndex,
        endIndex,
        value: String(p),
      });
      titleSegments.push({ start: startIndex, end: endIndex, strip: true });
      continue;
    }

    if (word.startsWith("@") && word.length > 1) {
      const needle = word.slice(1).toLowerCase();
      const matched = members.find(
        (mem) =>
          mem.display_name.toLowerCase() === needle ||
          mem.display_name.toLowerCase().startsWith(needle) ||
          (mem.email && mem.email.toLowerCase().split("@")[0] === needle),
      );
      if (matched) {
        if (!assigneeIds.includes(matched.id)) {
          assigneeIds.push(matched.id);
        }
        tokens.push({
          kind: "assignee",
          raw: word,
          label: `@${matched.display_name}`,
          startIndex,
          endIndex,
          value: matched.id,
        });
        titleSegments.push({ start: startIndex, end: endIndex, strip: true });
        continue;
      }
    }

    if (word.startsWith("#") && word.length > 1) {
      const needle = word.slice(1).toLowerCase();
      const matched = tags.find(
        (t) =>
          t.name.toLowerCase() === needle ||
          t.name.toLowerCase().startsWith(needle),
      );
      if (matched) {
        if (!tagIds.includes(matched.id)) {
          tagIds.push(matched.id);
        }
        tokens.push({
          kind: "tag",
          raw: word,
          label: `#${matched.name}`,
          startIndex,
          endIndex,
          value: matched.id,
        });
        titleSegments.push({ start: startIndex, end: endIndex, strip: true });
        continue;
      }
    }

    const parsedDate = parseDateWord(word, now);
    if (parsedDate) {
      dueAtMs = parsedDate.dueAtMs;
      if (parsedDate.plannedTodayDate) {
        plannedTodayDate = parsedDate.plannedTodayDate;
      }
      tokens.push({
        kind: "date",
        raw: word,
        label: parsedDate.label,
        startIndex,
        endIndex,
        value: parsedDate.dueAtMs,
      });
      titleSegments.push({ start: startIndex, end: endIndex, strip: true });
      continue;
    }

    titleSegments.push({ start: startIndex, end: endIndex, strip: false });
  }

  const keptWords = titleSegments
    .filter((seg) => !seg.strip)
    .map((seg) => rawInput.slice(seg.start, seg.end));
  const cleanTitle = keptWords.join(" ").trim();

  return {
    cleanTitle,
    dueAtMs,
    plannedTodayDate,
    priority,
    assigneeIds,
    tagIds,
    tokens,
  };
}

export function tokenSpanKey(token: ParsedToken): string {
  return `${token.startIndex}:${token.raw}`;
}
