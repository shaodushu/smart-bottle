"use client";

import { useQuery } from "@tanstack/react-query";
import { Spin } from "antd";
import { useRouter } from "next/navigation";
import { useEffect } from "react";

import AppShell from "@/components/AppShell";
import { apiGet, setCsrfToken } from "@/lib/api";
import type { AuthResponse } from "@/lib/types";

export default function DashboardLayout({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  const { data, error, isLoading } = useQuery({
    queryKey: ["me"],
    queryFn: () => apiGet<AuthResponse>("/api/v1/admin/auth/me"),
    retry: false,
    staleTime: 60_000,
  });

  useEffect(() => {
    if (data) setCsrfToken(data.csrf_token);
  }, [data]);

  useEffect(() => {
    if (!isLoading && (error || !data)) {
      router.replace("/login");
    }
  }, [data, error, isLoading, router]);

  if (isLoading || !data) {
    return (
      <div style={{ minHeight: "100vh", display: "grid", placeItems: "center" }}>
        <Spin size="large" />
      </div>
    );
  }

  return <AppShell user={data.user}>{children}</AppShell>;
}
