"use client";

import { ReloadOutlined } from "@ant-design/icons";
import { useQuery } from "@tanstack/react-query";
import { Alert, Button, Input, Space, Table, Tag, Tooltip, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { apiGet } from "@/lib/api";
import { formatDateTime, formatRelative } from "@/lib/format";
import type { AuditLog, Page } from "@/lib/types";

export default function AuditPage() {
  const [action, setAction] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(30);

  const params = new URLSearchParams({ page: String(page), page_size: String(pageSize) });
  if (action.trim()) params.set("action", action.trim());

  const logs = useQuery({
    queryKey: ["audit", action, page, pageSize],
    queryFn: () => apiGet<Page<AuditLog>>(`/api/v1/admin/audit-logs?${params.toString()}`),
    refetchInterval: 30000,
  });

  const columns: ColumnsType<AuditLog> = [
    {
      title: "时间",
      dataIndex: "created_at",
      width: 160,
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>{formatRelative(value)}</Tooltip>
      ),
    },
    {
      title: "操作人",
      dataIndex: "actor_username",
      width: 120,
      render: (value: string | null) => value || "系统",
    },
    {
      title: "动作",
      dataIndex: "action",
      width: 180,
      render: (value: string) => <Tag>{value}</Tag>,
    },
    {
      title: "对象",
      key: "target",
      width: 220,
      render: (_, log) =>
        log.target_type ? (
          <span className="mono">
            {log.target_type}:{log.target_id}
          </span>
        ) : (
          "—"
        ),
    },
    {
      title: "详情",
      dataIndex: "detail",
      render: (value: Record<string, unknown> | null) =>
        value ? (
          <Typography.Text className="mono" ellipsis={{ tooltip: JSON.stringify(value) }}>
            {JSON.stringify(value)}
          </Typography.Text>
        ) : (
          "—"
        ),
    },
    {
      title: "来源 IP",
      dataIndex: "ip_address",
      width: 130,
      render: (value: string | null) => <span className="mono">{value || "—"}</span>,
    },
  ];

  return (
    <>
      <PageHeader
        title="审计日志"
        subtitle="管理员登录、设备改名、固件与升级部署操作记录"
        extra={
          <Button icon={<ReloadOutlined />} onClick={() => logs.refetch()}>
            刷新
          </Button>
        }
      />

      <Space style={{ marginBottom: 16 }}>
        <Input.Search
          allowClear
          placeholder="按动作筛选，如 deployment_create"
          style={{ width: 280 }}
          onSearch={(value) => {
            setAction(value);
            setPage(1);
          }}
        />
      </Space>

      {logs.error ? (
        <Alert
          type="error"
          showIcon
          title="审计日志加载失败"
          description={logs.error instanceof Error ? logs.error.message : "请稍后重试"}
          style={{ marginBottom: 16 }}
        />
      ) : null}

      <Table<AuditLog>
        rowKey="id"
        columns={columns}
        dataSource={logs.data?.items ?? []}
        loading={logs.isLoading}
        pagination={{
          current: page,
          pageSize,
          total: logs.data?.total ?? 0,
          showSizeChanger: true,
          showTotal: (total) => `共 ${total} 条记录`,
          onChange: (nextPage, nextSize) => {
            setPage(nextPage);
            setPageSize(nextSize);
          },
        }}
        locale={{ emptyText: "暂无审计记录" }}
      />
    </>
  );
}
