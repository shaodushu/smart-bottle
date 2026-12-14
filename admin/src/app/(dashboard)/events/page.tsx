"use client";

import { ReloadOutlined } from "@ant-design/icons";
import { useQuery } from "@tanstack/react-query";
import { Alert, Button, Select, Space, Table, Tag, Tooltip } from "antd";
import type { ColumnsType } from "antd/es/table";
import Link from "next/link";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { apiGet } from "@/lib/api";
import { eventTypeColor, eventTypeLabel, formatDateTime, formatRelative } from "@/lib/format";
import type { DeviceEvent, Page } from "@/lib/types";

const EVENT_TYPES = [
  { value: "", label: "全部类型" },
  { value: "online", label: "上线" },
  { value: "offline", label: "离线" },
  { value: "registered", label: "首次注册" },
  { value: "provisioned", label: "烧录完成" },
  { value: "activated", label: "设备激活" },
  { value: "revoked", label: "设备吊销" },
  { value: "claim_code_sent", label: "发送认领码" },
  { value: "bound", label: "绑定账号" },
  { value: "unbound", label: "解绑账号" },
  { value: "fw_changed", label: "固件变化" },
  { value: "ota_command_sent", label: "下发升级" },
  { value: "ota_success", label: "升级成功" },
  { value: "ota_failed", label: "升级失败" },
  { value: "ota_cancelled", label: "升级取消" },
];

export default function EventsPage() {
  const [type, setType] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(30);

  const params = new URLSearchParams({ page: String(page), page_size: String(pageSize) });
  if (type) params.set("type", type);

  const events = useQuery({
    queryKey: ["events", type, page, pageSize],
    queryFn: () => apiGet<Page<DeviceEvent>>(`/api/v1/admin/events?${params.toString()}`),
    refetchInterval: 10000,
    placeholderData: (previous) => previous,
  });

  const columns: ColumnsType<DeviceEvent> = [
    {
      title: "时间",
      dataIndex: "created_at",
      width: 160,
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>{formatRelative(value)}</Tooltip>
      ),
    },
    {
      title: "设备",
      key: "device",
      width: 200,
      render: (_, event) => (
        <Link href={`/devices/${event.device_id}`}>
          {event.device_name || event.device_id}
        </Link>
      ),
    },
    {
      title: "类型",
      dataIndex: "type",
      width: 150,
      render: (value: string) => (
        <Tag color={eventTypeColor(value)}>{eventTypeLabel(value)}</Tag>
      ),
    },
    {
      title: "内容",
      dataIndex: "message",
      render: (value: string | null) => value || "—",
    },
  ];

  return (
    <>
      <PageHeader
        title="设备事件"
        subtitle="上线、离线、固件变化与 OTA 全链路事件"
        extra={
          <Button icon={<ReloadOutlined />} onClick={() => events.refetch()}>
            刷新
          </Button>
        }
      />

      <Space style={{ marginBottom: 16 }}>
        <Select
          value={type}
          style={{ width: 180 }}
          options={EVENT_TYPES}
          onChange={(value) => {
            setType(value);
            setPage(1);
          }}
        />
      </Space>

      {events.error ? (
        <Alert
          type="error"
          showIcon
          title="事件加载失败"
          description={events.error instanceof Error ? events.error.message : "请稍后重试"}
          style={{ marginBottom: 16 }}
        />
      ) : null}

      <Table<DeviceEvent>
        rowKey="id"
        columns={columns}
        dataSource={events.data?.items ?? []}
        loading={events.isLoading}
        pagination={{
          current: page,
          pageSize,
          total: events.data?.total ?? 0,
          showSizeChanger: true,
          showTotal: (total) => `共 ${total} 条事件`,
          onChange: (nextPage, nextSize) => {
            setPage(nextPage);
            setPageSize(nextSize);
          },
        }}
        locale={{ emptyText: "暂无设备事件" }}
      />
    </>
  );
}
