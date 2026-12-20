"use client";

import { ReloadOutlined } from "@ant-design/icons";
import { useQuery } from "@tanstack/react-query";
import { Alert, Button, Input, Space, Table, Tag, Tooltip, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { apiGet } from "@/lib/api";
import { formatDateTime, formatRelative } from "@/lib/format";
import type { EmailCodeRecord } from "@/lib/types";

const PURPOSE_LABEL: Record<string, string> = {
  login: "App 登录",
  admin_login: "管理员登录",
  claim: "设备认领",
};

const STATUS_META: Record<EmailCodeRecord["status"], { color: string; label: string }> = {
  valid: { color: "success", label: "有效" },
  expired: { color: "warning", label: "已过期" },
  used: { color: "default", label: "已使用" },
};

export default function EmailCodesPage() {
  const [email, setEmail] = useState("");
  const [limit, setLimit] = useState(50);

  const params = new URLSearchParams({ limit: String(limit) });
  if (email.trim()) params.set("email", email.trim());

  const codes = useQuery({
    queryKey: ["email-codes", email, limit],
    queryFn: () => apiGet<EmailCodeRecord[]>(`/api/v1/admin/email-codes?${params.toString()}`),
    refetchInterval: 5000,
  });

  const columns: ColumnsType<EmailCodeRecord> = [
    {
      title: "发送时间",
      dataIndex: "created_at",
      width: 150,
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>{formatRelative(value)}</Tooltip>
      ),
    },
    {
      title: "邮箱",
      dataIndex: "email",
      render: (value: string) => <span className="mono">{value}</span>,
    },
    {
      title: "用途",
      dataIndex: "purpose",
      width: 110,
      render: (value: string) => <Tag>{PURPOSE_LABEL[value] ?? value}</Tag>,
    },
    {
      title: "验证码",
      dataIndex: "code",
      width: 120,
      render: (value: string | null) =>
        value ? (
          <Typography.Text
            copyable={{ text: value }}
            style={{ fontSize: 20, fontWeight: 700, letterSpacing: 2 }}
          >
            {value}
          </Typography.Text>
        ) : (
          <span className="muted">—</span>
        ),
    },
    {
      title: "状态",
      dataIndex: "status",
      width: 90,
      render: (value: EmailCodeRecord["status"]) => {
        const meta = STATUS_META[value] ?? { color: "default", label: value };
        return <Tag color={meta.color}>{meta.label}</Tag>;
      },
    },
    {
      title: "尝试次数",
      dataIndex: "attempts",
      width: 90,
      render: (value: number) => `${value} 次`,
    },
    {
      title: "过期时间",
      dataIndex: "expires_at",
      width: 160,
      render: (value: string) => formatDateTime(value),
    },
    {
      title: "请求 IP",
      dataIndex: "requested_ip",
      width: 140,
      render: (value: string | null) => (
        <span className="mono muted">{value || "—"}</span>
      ),
    },
  ];

  return (
    <>
      <PageHeader
        title="验证码记录"
        subtitle="临时测试页：查看最近的邮箱验证码（含明文），每 5 秒自动刷新；上线前请移除"
        extra={
          <Space>
            <Input
              allowClear
              placeholder="按邮箱筛选"
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              style={{ width: 220 }}
            />
            <Button
              icon={<ReloadOutlined />}
              loading={codes.isFetching}
              onClick={() => codes.refetch()}
            >
              刷新
            </Button>
          </Space>
        }
      />
      {codes.error ? (
        <Alert
          type="error"
          showIcon
          title={`加载失败：${(codes.error as Error).message}`}
          style={{ marginBottom: 16 }}
        />
      ) : null}
      <Table<EmailCodeRecord>
        rowKey="id"
        size="middle"
        loading={codes.isLoading}
        columns={columns}
        dataSource={codes.data ?? []}
        pagination={{
          pageSize: limit,
          showSizeChanger: true,
          pageSizeOptions: [20, 50, 100, 200],
          onChange: (_, size) => setLimit(size),
          showTotal: (total) => `共 ${total} 条`,
        }}
        locale={{ emptyText: "还没有验证码记录，去 App 登录页点一次「发送验证码」试试" }}
      />
    </>
  );
}
