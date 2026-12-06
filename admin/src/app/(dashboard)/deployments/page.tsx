"use client";

import { ReloadOutlined, RocketOutlined } from "@ant-design/icons";
import { useQuery } from "@tanstack/react-query";
import { Alert, Button, Progress, Select, Space, Table, Tag, Tooltip } from "antd";
import type { ColumnsType } from "antd/es/table";
import Link from "next/link";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { apiGet } from "@/lib/api";
import {
  formatDateTime,
  formatRelative,
  modelLabel,
  statusColor,
  statusText,
} from "@/lib/format";
import type { Deployment, Page } from "@/lib/types";

const STATUS_OPTIONS = [
  { value: "", label: "全部状态" },
  { value: "pending", label: "待下发" },
  { value: "running", label: "进行中" },
  { value: "success", label: "成功" },
  { value: "partial", label: "部分成功" },
  { value: "failed", label: "失败" },
  { value: "cancelled", label: "已取消" },
];

export default function DeploymentsPage() {
  const [status, setStatus] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(20);

  const params = new URLSearchParams({
    page: String(page),
    page_size: String(pageSize),
  });
  if (status) params.set("status", status);

  const deployments = useQuery({
    queryKey: ["deployments", status, page, pageSize],
    queryFn: () => apiGet<Page<Deployment>>(`/api/v1/admin/deployments?${params.toString()}`),
    refetchInterval: 5000,
    placeholderData: (previous) => previous,
  });

  const columns: ColumnsType<Deployment> = [
    {
      title: "部署",
      key: "deployment",
      width: 240,
      render: (_, deployment) => (
        <div>
          <Link href={`/deployments/${deployment.id}`} style={{ fontWeight: 700 }}>
            {deployment.name}
          </Link>
          <div className="muted mono" style={{ marginTop: 4 }}>
            {deployment.id.slice(0, 8)}
          </div>
        </div>
      ),
    },
    {
      title: "固件",
      key: "firmware",
      width: 190,
      render: (_, deployment) => (
        <div>
          <Tag color="blue">v{deployment.firmware.version}</Tag>
          <div className="muted" style={{ fontSize: 12, marginTop: 4 }}>
            {modelLabel(deployment.firmware.model)}
          </div>
        </div>
      ),
    },
    {
      title: "目标",
      key: "target",
      width: 130,
      render: (_, deployment) =>
        deployment.target.type === "all" ? (
          <span>全部该型号</span>
        ) : (
          <span>手选 {deployment.target.device_ids?.length ?? 0} 台</span>
        ),
    },
    {
      title: "状态",
      dataIndex: "status",
      width: 110,
      render: (value: string) => <Tag color={statusColor(value)}>{statusText(value)}</Tag>,
    },
    {
      title: "进度",
      key: "progress",
      width: 220,
      render: (_, deployment) => (
        <div>
          <Progress
            percent={deployment.progress_percent}
            size="small"
            strokeColor={deployment.failed_count > 0 ? "#F79009" : "#12B76A"}
          />
          <div className="muted" style={{ fontSize: 12 }}>
            成功 {deployment.success_count} · 失败 {deployment.failed_count} · 待下发{" "}
            {deployment.pending_count} / 共 {deployment.total_count}
          </div>
        </div>
      ),
    },
    {
      title: "创建时间",
      dataIndex: "created_at",
      width: 150,
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>{formatRelative(value)}</Tooltip>
      ),
    },
    {
      title: "操作",
      key: "actions",
      width: 90,
      fixed: "right",
      render: (_, deployment) => (
        <Link href={`/deployments/${deployment.id}`}>
          <Button type="link" size="small">
            详情
          </Button>
        </Link>
      ),
    },
  ];

  return (
    <>
      <PageHeader
        title="升级部署"
        subtitle="选择固件与目标设备，通过 MQTT 推送远程升级"
        extra={
          <Space>
            <Button icon={<ReloadOutlined />} onClick={() => deployments.refetch()}>
              刷新
            </Button>
            <Link href="/deployments/new">
              <Button type="primary" icon={<RocketOutlined />}>
                新建升级
              </Button>
            </Link>
          </Space>
        }
      />

      <Space style={{ marginBottom: 16 }}>
        <Select
          value={status}
          style={{ width: 150 }}
          options={STATUS_OPTIONS}
          onChange={(value) => {
            setStatus(value);
            setPage(1);
          }}
        />
      </Space>

      {deployments.error ? (
        <Alert
          type="error"
          showIcon
          title="部署列表加载失败"
          description={deployments.error instanceof Error ? deployments.error.message : "请稍后重试"}
          action={<Button onClick={() => deployments.refetch()}>重试</Button>}
          style={{ marginBottom: 16 }}
        />
      ) : null}

      <Table<Deployment>
        rowKey="id"
        columns={columns}
        dataSource={deployments.data?.items ?? []}
        loading={deployments.isLoading}
        scroll={{ x: 1100 }}
        pagination={{
          current: page,
          pageSize,
          total: deployments.data?.total ?? 0,
          showSizeChanger: true,
          showTotal: (total) => `共 ${total} 个部署`,
          onChange: (nextPage, nextSize) => {
            setPage(nextPage);
            setPageSize(nextSize);
          },
        }}
        locale={{ emptyText: "还没有升级部署" }}
      />
    </>
  );
}
