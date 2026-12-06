"use client";

import { ArrowLeftOutlined, EditOutlined, ReloadOutlined, RocketOutlined } from "@ant-design/icons";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Alert,
  App,
  Button,
  Card,
  Col,
  Descriptions,
  Empty,
  Form,
  Input,
  Modal,
  Row,
  Skeleton,
  Space,
  Table,
  Tag,
  Tooltip,
} from "antd";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { Sparkline } from "@/components/Sparkline";
import { StatusDot } from "@/components/StatusDot";
import { apiGet, apiPatch } from "@/lib/api";
import {
  deviceStatusText,
  eventTypeColor,
  eventTypeLabel,
  formatDateTime,
  formatRelative,
  formatUptime,
  modelLabel,
  signalLabel,
  statusColor,
  statusText,
} from "@/lib/format";
import type { DeviceDetail, Heartbeat, TaskBrief } from "@/lib/types";

export default function DeviceDetailPage() {
  const params = useParams<{ id: string }>();
  const deviceId = String(params.id);
  const queryClient = useQueryClient();
  const { message } = App.useApp();
  const [editOpen, setEditOpen] = useState(false);
  const [form] = Form.useForm<{ name: string; notes?: string }>();

  const device = useQuery({
    queryKey: ["device", deviceId],
    queryFn: () => apiGet<DeviceDetail>(`/api/v1/admin/devices/${encodeURIComponent(deviceId)}`),
    refetchInterval: 3000,
  });

  const update = useMutation({
    mutationFn: (values: { name: string; notes?: string }) =>
      apiPatch(`/api/v1/admin/devices/${encodeURIComponent(deviceId)}`, values),
    onSuccess: () => {
      message.success("已保存");
      setEditOpen(false);
      queryClient.invalidateQueries({ queryKey: ["device", deviceId] });
      queryClient.invalidateQueries({ queryKey: ["devices"] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  if (device.isLoading) {
    return (
      <>
        <PageHeader title="设备详情" />
        <Skeleton active paragraph={{ rows: 10 }} />
      </>
    );
  }

  if (device.error || !device.data) {
    return (
      <>
        <PageHeader title="设备详情" extra={<Link href="/devices"><Button icon={<ArrowLeftOutlined />}>返回设备</Button></Link>} />
        <Alert
          type="error"
          showIcon
          title="设备加载失败"
          description={device.error instanceof Error ? device.error.message : "设备不存在"}
          action={<Button onClick={() => device.refetch()}>重试</Button>}
        />
      </>
    );
  }

  const data = device.data;
  const rssiValues = [...data.heartbeats]
    .reverse()
    .map((item) => item.rssi_dbm)
    .filter((value): value is number => value !== null);

  const heartbeatColumns = [
    {
      title: "时间",
      dataIndex: "received_at",
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>{formatRelative(value)}</Tooltip>
      ),
    },
    { title: "固件", dataIndex: "fw_version", render: (value: string | null) => (value ? `v${value}` : "—") },
    { title: "信号", dataIndex: "rssi_dbm", render: (value: number | null) => (value === null ? "—" : `${value} dBm`) },
    { title: "运行时长", dataIndex: "uptime_s", render: (value: number | null) => formatUptime(value) },
    { title: "重量", dataIndex: "weight_g", render: (value: number | null) => (value === null ? "—" : `${value} g`) },
    { title: "SSID", dataIndex: "ssid", render: (value: string | null) => value || "—" },
  ];

  const taskColumns = [
    {
      title: "任务",
      dataIndex: "id",
      render: (value: string) => <span className="mono">{value.slice(0, 8)}</span>,
    },
    {
      title: "目标版本",
      dataIndex: "to_version",
      render: (value: string, task: TaskBrief) =>
        task.from_version ? `${task.from_version} → ${value}` : value,
    },
    {
      title: "状态",
      dataIndex: "status",
      render: (value: string) => <Tag color={statusColor(value)}>{statusText(value)}</Tag>,
    },
    { title: "进度", dataIndex: "progress", render: (value: number) => `${value}%` },
    {
      title: "时间",
      dataIndex: "created_at",
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>{formatRelative(value)}</Tooltip>
      ),
    },
  ];

  return (
    <>
      <PageHeader
        title={
          <Space size={12}>
            <StatusDot online={data.online} />
            {data.name}
            <Tag color={data.online ? "success" : "default"}>{deviceStatusText(data)}</Tag>
          </Space>
        }
        subtitle={
          <Space wrap size={12}>
            <span className="mono">{data.id}</span>
            <span>{modelLabel(data.model)}</span>
            <span>{data.fw_version ? `v${data.fw_version}` : "固件未知"}</span>
            <span>最后心跳 {formatRelative(data.last_heartbeat_at)}</span>
          </Space>
        }
        extra={
          <Space>
            <Link href="/devices">
              <Button icon={<ArrowLeftOutlined />}>返回</Button>
            </Link>
            <Button
              icon={<EditOutlined />}
              onClick={() => {
                form.setFieldsValue({ name: data.name, notes: data.notes ?? "" });
                setEditOpen(true);
              }}
            >
              编辑
            </Button>
            <Button icon={<ReloadOutlined />} onClick={() => device.refetch()}>
              刷新
            </Button>
            <Link href={`/deployments/new?device_id=${encodeURIComponent(data.id)}`}>
              <Button type="primary" icon={<RocketOutlined />}>
                发起升级
              </Button>
            </Link>
          </Space>
        }
      />

      <Row gutter={[16, 16]}>
        <Col xs={24} xl={14}>
          <Card variant="borderless" title="设备信息">
            <Descriptions column={2} size="small" colon={false}>
              <Descriptions.Item label="在线状态">
                <Tag color={data.online ? "success" : "default"}>{deviceStatusText(data)}</Tag>
              </Descriptions.Item>
              <Descriptions.Item label="固件版本">
                {data.fw_version ? `v${data.fw_version}` : "—"}
              </Descriptions.Item>
              <Descriptions.Item label="信号">
                {data.rssi_dbm === null ? "—" : `${signalLabel(data.rssi_dbm)} · ${data.rssi_dbm} dBm`}
              </Descriptions.Item>
              <Descriptions.Item label="运行时长">{formatUptime(data.uptime_s)}</Descriptions.Item>
              <Descriptions.Item label="空闲内存">
                {data.free_heap_bytes ? `${(data.free_heap_bytes / 1024).toFixed(0)} KB` : "—"}
              </Descriptions.Item>
              <Descriptions.Item label="台面重量">
                {data.weight_g === null ? "—" : `${data.weight_g} g`}
              </Descriptions.Item>
              <Descriptions.Item label="IP 地址">{data.ip_address || "—"}</Descriptions.Item>
              <Descriptions.Item label="Wi-Fi">{data.ssid || "—"}</Descriptions.Item>
              <Descriptions.Item label="芯片">{data.chip || "—"}</Descriptions.Item>
              <Descriptions.Item label="MAC">{data.mac || "—"}</Descriptions.Item>
              <Descriptions.Item label="首次上报">{formatDateTime(data.first_seen_at)}</Descriptions.Item>
              <Descriptions.Item label="最近心跳">{formatDateTime(data.last_heartbeat_at)}</Descriptions.Item>
              <Descriptions.Item label="备注" span={2}>
                {data.notes || <span className="muted">暂无备注</span>}
              </Descriptions.Item>
            </Descriptions>
          </Card>
          <Card variant="borderless" title="信号趋势（最近心跳）" style={{ marginTop: 16 }}>
            <Sparkline values={rssiValues} />
          </Card>
        </Col>
        <Col xs={24} xl={10}>
          <Card variant="borderless" title="最近事件">
            {data.recent_events.length === 0 ? (
              <Empty description="暂无事件" image={Empty.PRESENTED_IMAGE_SIMPLE} />
            ) : (
              <div>
                {data.recent_events.map((event) => (
                  <div
                    key={event.id}
                    style={{
                      padding: "10px 0",
                      borderBottom: "1px dashed var(--brand-line)",
                    }}
                  >
                    <Space size={8}>
                      <Tag color={eventTypeColor(event.type)}>
                        {eventTypeLabel(event.type)}
                      </Tag>
                      <span className="muted" style={{ fontSize: 12 }}>
                        {formatRelative(event.created_at)}
                      </span>
                    </Space>
                    <div className="muted" style={{ marginTop: 4, fontSize: 13 }}>
                      {event.message || "—"}
                    </div>
                  </div>
                ))}
              </div>
            )}
          </Card>
        </Col>
      </Row>

      <Card variant="borderless" title="升级历史" style={{ marginTop: 16 }}>
        <Table<TaskBrief>
          rowKey="id"
          size="small"
          columns={taskColumns}
          dataSource={data.recent_tasks}
          pagination={false}
          locale={{ emptyText: "还没有升级任务" }}
        />
      </Card>

      <Card variant="borderless" title="最近心跳" style={{ marginTop: 16 }}>
        <Table<Heartbeat>
          rowKey="id"
          size="small"
          columns={heartbeatColumns}
          dataSource={data.heartbeats}
          pagination={{ pageSize: 8, showSizeChanger: false }}
          locale={{ emptyText: "还没有心跳" }}
        />
      </Card>

      <Modal
        title="编辑设备"
        open={editOpen}
        onCancel={() => setEditOpen(false)}
        onOk={() => form.submit()}
        confirmLoading={update.isPending}
        okText="保存"
        cancelText="取消"
      >
        <Form form={form} layout="vertical" onFinish={(values) => update.mutate(values)}>
          <Form.Item
            name="name"
            label="设备名称"
            rules={[{ required: true, message: "请输入设备名称" }]}
          >
            <Input maxLength={128} />
          </Form.Item>
          <Form.Item name="notes" label="备注">
            <Input.TextArea rows={4} maxLength={2000} showCount />
          </Form.Item>
        </Form>
      </Modal>
    </>
  );
}
