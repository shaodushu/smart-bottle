"use client";

import { ReloadOutlined, RocketOutlined } from "@ant-design/icons";
import { useQuery } from "@tanstack/react-query";
import {
  Alert,
  Button,
  Input,
  Progress,
  Select,
  Space,
  Table,
  Tag,
  Tooltip,
} from "antd";
import type { ColumnsType } from "antd/es/table";
import Link from "next/link";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { StatusDot } from "@/components/StatusDot";
import { apiGet } from "@/lib/api";
import {
  deviceProvisioningColor,
  deviceProvisioningText,
  deviceStatusText,
  formatDateTime,
  formatRelative,
  modelLabel,
  signalLabel,
  statusText,
  waterGrade,
} from "@/lib/format";
import type { Device, Page } from "@/lib/types";

export default function DevicesPage() {
  const [q, setQ] = useState("");
  const [status, setStatus] = useState<"all" | "online" | "offline">("all");
  const [provisioningStatus, setProvisioningStatus] = useState<string | undefined>();
  const [model, setModel] = useState<string | undefined>();
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(20);

  const params = new URLSearchParams({
    page: String(page),
    page_size: String(pageSize),
    sort: "last_seen_at",
    order: "desc",
  });
  if (q.trim()) params.set("q", q.trim());
  if (status !== "all") params.set("online", status === "online" ? "true" : "false");
  if (provisioningStatus) params.set("status", provisioningStatus);
  if (model) params.set("model", model);

  const devices = useQuery({
    queryKey: [
      "devices",
      q,
      status,
      provisioningStatus,
      model,
      page,
      pageSize,
    ],
    queryFn: () => apiGet<Page<Device>>(`/api/v1/admin/devices?${params.toString()}`),
    refetchInterval: 5000,
    placeholderData: (previous) => previous,
  });

  const columns: ColumnsType<Device> = [
    {
      title: "设备",
      key: "device",
      fixed: "left",
      width: 210,
      render: (_, device) => (
        <div>
          <Space size={8}>
            <StatusDot online={device.online} />
            <Link href={`/devices/${device.id}`} style={{ fontWeight: 700 }}>
              {device.name}
            </Link>
          </Space>
          <div className="muted mono" style={{ marginTop: 4 }}>
            {device.id}
          </div>
        </div>
      ),
    },
    {
      title: "状态",
      key: "status",
      width: 110,
      render: (_, device) => (
        <Tag color={device.online ? "success" : "default"}>
          {deviceStatusText(device)}
        </Tag>
      ),
    },
    {
      title: "接入状态",
      dataIndex: "status",
      width: 130,
      render: (value: string) => (
        <Tag color={deviceProvisioningColor(value)}>
          {deviceProvisioningText(value)}
        </Tag>
      ),
    },
    {
      title: "型号",
      key: "model",
      width: 130,
      render: (_value, record) => modelLabel(record.hardware_model ?? record.model),
    },
    {
      title: "固件",
      dataIndex: "fw_version",
      width: 100,
      render: (value: string | null) =>
        value ? <Tag color="blue">v{value}</Tag> : <span className="muted">未知</span>,
    },
    {
      title: "信号",
      key: "signal",
      width: 100,
      render: (_, device) =>
        device.rssi_dbm === null ? (
          <span className="muted">—</span>
        ) : (
          <span>
            {signalLabel(device.rssi_dbm)}{" "}
            <span className="muted mono">{device.rssi_dbm} dBm</span>
          </span>
        ),
    },
    {
      title: "水质",
      key: "water",
      width: 150,
      render: (_, device) => {
        if (device.tds_ppm === null) return <span className="muted">—</span>;
        const grade = waterGrade(device.tds_ppm);
        return (
          <Space size={4}>
            <Tag color={grade.color}>{grade.label}</Tag>
            <span>{device.tds_ppm} ppm</span>
            {device.battery_pct !== null ? (
              <span className="muted">{device.battery_pct}%</span>
            ) : null}
          </Space>
        );
      },
    },
    {
      title: "最后心跳",
      key: "heartbeat",
      width: 150,
      render: (_, device) => (
        <Tooltip title={formatDateTime(device.last_heartbeat_at)}>
          <span className={device.online ? "" : "muted"}>
            {device.last_seen_seconds_ago !== null
              ? formatRelative(device.last_heartbeat_at)
              : "从未"}
          </span>
        </Tooltip>
      ),
    },
    {
      title: "网络",
      key: "network",
      width: 170,
      render: (_, device) => (
        <div>
          <div className="mono">{device.ip_address || "—"}</div>
          <div className="muted" style={{ fontSize: 12 }}>
            {device.ssid || "—"}
          </div>
        </div>
      ),
    },
    {
      title: "当前任务",
      key: "task",
      width: 190,
      render: (_, device) =>
        device.active_task ? (
          <div>
            <Space size={6}>
              <Tag color="processing">{statusText(device.active_task.status)}</Tag>
              <span className="muted" style={{ fontSize: 12 }}>
                v{device.active_task.to_version}
              </span>
            </Space>
            <Progress
              percent={device.active_task.progress}
              size="small"
              showInfo={false}
              style={{ marginTop: 4 }}
            />
          </div>
        ) : (
          <span className="muted">—</span>
        ),
    },
    {
      title: "操作",
      key: "actions",
      fixed: "right",
      width: 150,
      render: (_, device) => (
        <Space size={4}>
          <Link href={`/devices/${device.id}`}>
            <Button size="small" type="link">
              详情
            </Button>
          </Link>
          <Link href={`/deployments/new?device_id=${encodeURIComponent(device.id)}`}>
            <Button size="small" type="link" icon={<RocketOutlined />}>
              升级
            </Button>
          </Link>
        </Space>
      ),
    },
  ];

  return (
    <>
      <PageHeader
        title="设备"
        subtitle="在线状态、心跳、固件版本与当前升级任务"
        extra={
          <Space>
            <Button icon={<ReloadOutlined />} onClick={() => devices.refetch()}>
              刷新
            </Button>
            <Link href="/deployments/new">
              <Button type="primary" icon={<RocketOutlined />}>
                发起升级
              </Button>
            </Link>
          </Space>
        }
      />

      <Space wrap style={{ marginBottom: 16 }}>
        <Input.Search
          allowClear
          placeholder="搜索设备 ID 或名称"
          style={{ width: 260 }}
          onSearch={(value) => {
            setQ(value);
            setPage(1);
          }}
        />
        <Select
          value={status}
          style={{ width: 130 }}
          onChange={(value) => {
            setStatus(value);
            setPage(1);
          }}
          options={[
            { value: "all", label: "全部状态" },
            { value: "online", label: "在线" },
            { value: "offline", label: "离线" },
          ]}
        />
        <Select
          allowClear
          value={provisioningStatus}
          placeholder="全部接入状态"
          style={{ width: 150 }}
          onChange={(value) => {
            setProvisioningStatus(value);
            setPage(1);
          }}
          options={[
            { value: "pending", label: "待烧录/待激活" },
            { value: "active", label: "已激活" },
            { value: "bound", label: "已绑定" },
            { value: "disabled", label: "已停用" },
            { value: "retired", label: "已报废" },
          ]}
        />
        <Select
          allowClear
          value={model}
          placeholder="全部型号"
          style={{ width: 170 }}
          onChange={(value) => {
            setModel(value);
            setPage(1);
          }}
          options={[
            { value: "smart-bottle-s3", label: "喝一杯水" },
            { value: "bottle-v2", label: "喝一杯水 v2（新款主控）" },
            { value: "camera-v1", label: "独立摄像头" },
            { value: "desk-dock-s3", label: "桌面基座 S3" },
            { value: "bottle-base-c3", label: "检测底座 C3" },
            { value: "unknown", label: "未知型号" },
          ]}
        />
      </Space>

      {devices.error ? (
        <Alert
          type="error"
          showIcon
          title="设备列表加载失败"
          description={devices.error instanceof Error ? devices.error.message : "请稍后重试"}
          action={<Button onClick={() => devices.refetch()}>重试</Button>}
          style={{ marginBottom: 16 }}
        />
      ) : null}

      <Table<Device>
        rowKey="id"
        columns={columns}
        dataSource={devices.data?.items ?? []}
        loading={devices.isLoading}
        scroll={{ x: 1350 }}
        pagination={{
          current: page,
          pageSize,
          total: devices.data?.total ?? 0,
          showSizeChanger: true,
          showTotal: (total) => `共 ${total} 台设备`,
          onChange: (nextPage, nextSize) => {
            setPage(nextPage);
            setPageSize(nextSize);
          },
        }}
        locale={{
          emptyText:
            "还没有设备。先在产线创建烧录任务，用户完成 BLE 配网与邮件认领后会出现在这里",
        }}
      />
    </>
  );
}
