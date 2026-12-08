import { describe, expect, test } from "bun:test";
import { parseQuickTaskInput, tokenSpanKey } from "./quick-parse";

describe("quick-parse", () => {
  // Monday 2025-12-08
  const refNow = new Date(2025, 11, 8, 10, 0, 0);
  const members = [
    { id: "u_alice", display_name: "Alice", email: "alice@example.com" },
    { id: "u_zhang", display_name: "张伟", email: "wei@example.com" },
  ];
  const tags = [
    { id: "t_bug", name: "Bug", color: "#ef4444" },
    { id: "t_fe", name: "前端", color: "#3b82f6" },
  ];

  test("parses Chinese dates, @member, #tag, and !priority", () => {
    const res = parseQuickTaskInput(
      "修复登录态过期问题 今天 @张伟 #前端 !1",
      { members, tags, now: refNow },
    );
    expect(res.cleanTitle).toBe("修复登录态过期问题");
    expect(res.plannedTodayDate).toBe("2025-12-08");
    expect(res.dueAtMs).toBeDefined();
    expect(res.priority).toBe(1);
    expect(res.assigneeIds).toEqual(["u_zhang"]);
    expect(res.tagIds).toEqual(["t_fe"]);
    expect(res.tokens.map((t) => t.kind)).toEqual([
      "date",
      "assignee",
      "tag",
      "priority",
    ]);
  });

  test("parses 明天, 后天, 下周三, MM-DD and YYYY-MM-DD", () => {
    const r1 = parseQuickTaskInput("对账 明天 !2", { now: refNow });
    expect(r1.cleanTitle).toBe("对账");
    expect(r1.priority).toBe(2);
    expect(new Date(Number(r1.dueAtMs)).getDate()).toBe(9);

    const r2 = parseQuickTaskInput("周会 下周三", { now: refNow });
    // Dec 8 is Mon -> next week Wed is Dec 17
    expect(new Date(Number(r2.dueAtMs)).getDate()).toBe(17);

    const r3 = parseQuickTaskInput("年度复盘 2025-12-31", { now: refNow });
    const d3 = new Date(Number(r3.dueAtMs));
    expect(d3.getFullYear()).toBe(2025);
    expect(d3.getMonth()).toBe(11);
    expect(d3.getDate()).toBe(31);
  });

  test("restores parsed token as plain text via single-backspace ignore span", () => {
    const raw = "购买 服务器 #前端";
    const first = parseQuickTaskInput(raw, { members, tags, now: refNow });
    expect(first.cleanTitle).toBe("购买 服务器");
    expect(first.tagIds).toEqual(["t_fe"]);

    const ignored = new Set<string>([tokenSpanKey(first.tokens[0])]);
    const restored = parseQuickTaskInput(raw, {
      members,
      tags,
      now: refNow,
      ignoredSpans: ignored,
    });
    expect(restored.cleanTitle).toBe("购买 服务器 #前端");
    expect(restored.tagIds).toEqual([]);
    expect(restored.tokens.length).toBe(0);
  });
});
