import { LoginForm } from "@/components/AuthForms";

export const dynamic = "force-dynamic";

export default async function LoginPage({
  searchParams,
}: {
  searchParams: Promise<{ next?: string }>;
}) {
  const sp = await searchParams;
  return (
    <main className="flex min-h-screen items-center justify-center bg-gradient-to-br from-indigo-50/70 via-slate-50 to-slate-100 p-6">
      <LoginForm nextUrl={sp?.next} />
    </main>
  );
}
