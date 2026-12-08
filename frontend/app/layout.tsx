import type { ReactNode } from "react";
import "./globals.css";

export const metadata = {
  title: "FlowBoard · 轻量级多用户待办与共享看板工作台",
  description: "个人 Todo 清单与团队共享看板同源工作空间",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="zh-CN">
      <body>{children}</body>
    </html>
  );
}
