"use client";

import { ArrowLeftOutlined, EditOutlined, KeyOutlined, ReloadOutlined, RocketOutlined } from "@ant-design/icons";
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
  Popconfirm,
  Row,
  Skeleton,
  Space,
  Statistic,
  Table,
  Tag,
  Tooltip,
  Typography,
} from "antd";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { Sparkline } from "@/components/Sparkline";
import { StatusDot } from "@/components/StatusDot";
import { apiGet, apiPatch, apiPost } from "@/lib/api";
import {
  batteryColor,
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
  waterGrade,
} from "@/lib/format";
import type { BindCode, DeviceDetail, Heartbeat, TaskBrief } from "@/lib/types";

const PROVISIONING_LABELS: Record<string, { text: string; color: string }> = {
  pending: { text: "待烧录/待激活", color: "gold" },
  active: { text: "已激活", color: "green" },
  bound: { text: "已绑定", color: "blue" },
  disabled: { text: "已停用", color: "red" },
  retired: { text: "已报废", color: "default" },
};

function provisioningText(status: string): string {
  return PROVISIONING_LABELS[status]?.text ?? status;
}

function provisioningColor(status: string): string {
  return PROVISIONING_LABELS[status]?.color ?? "default";
}

export default function DeviceDetailPage() {
  const params = useParams<{ id: string }>();
  const deviceId = String(params.id);
  const queryClient = useQueryClient();
  const { message } = App.useApp();
  const [editOpen, setEditOpen] = useState(false);
  const [resendOpen, setResendOpen] = useState(false);
  const [resendEmail, setResendEmail] = useState("");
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

  const rotateCode = useMutation({
    mutationFn: () =>
      apiPost<BindCode>(`/api/v1/admin/devices/${encodeURIComponent(deviceId)}/bind-code`, {}),
    onSuccess: () => {
      message.success("绑定码已轮换，旧绑定码立即失效");
      queryClient.invalidateQueries({ queryKey: ["device", deviceId] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const resendClaim = useMutation({
    mutationFn: (email: string) =>
      apiPost(`/api/v1/admin/devices/${encodeURIComponent(deviceId)}/claim-code/resend`, {
        email,
      }),
    onSuccess: () => {
      message.success("认领码已发送到指定邮箱");
      setResendOpen(false);
      setResendEmail("");
      queryClient.invalidateQueries({ queryKey: ["device", deviceId] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const revokeDevice = useMutation({
    mutationFn: () =>
      apiPost(`/api/v1/admin/devices/${encodeURIComponent(deviceId)}/revoke`, {}),
    onSuccess: () => {
      message.success("设备已吊销");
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
  const activityKindLabel: Record<string, string> = {
    drink: "喝水",
    posture: "坐姿",
    water: "水质",
    reminder: "提醒",
  };
  const orderedHeartbeats = [...data.heartbeats].reverse();
  const rssiValues = orderedHeartbeats
    .map((item) => item.rssi_dbm)
    .filter((value): value is number => value !== null);
  const tdsValues = orderedHeartbeats
    .map((item) => item.tds_ppm)
    .filter((value): value is number => value !== null);
  const turbidityValues = orderedHeartbeats
    .map((item) => item.turbidity_ntu)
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
    { title: "水温", dataIndex: "water_temp_c", render: (value: number | null) => (value === null ? "—" : `${value.toFixed(1)} °C`) },
    {
      title: "TDS",
      dataIndex: "tds_ppm",
      render: (value: number | null) => {
        if (value === null) return "—";
        const grade = waterGrade(value);
        return (
          <Space size={4}>
            <Tag color={grade.color}>{grade.label}</Tag>
            {value} ppm
          </Space>
        );
      },
    },
    { title: "浊度", dataIndex: "turbidity_ntu", render: (value: number | null) => (value === null ? "—" : `${value.toFixed(1)} NTU`) },
    {
      title: "电量",
      dataIndex: "battery_pct",
      render: (value: number | null) =>
        value === null ? "—" : <Tag color={batteryColor(value)}>{value}%</Tag>,
    },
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
            <span>{modelLabel(data.hardware_model ?? data.model)}</span>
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
          <Card variant="borderless" title="设备信息与硬件状态">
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
              <Descriptions.Item label="校准误差">
                {data.calibration_error_g === null ? "—" : `${data.calibration_error_g.toFixed(1)} g`}
              </Descriptions.Item>
              <Descriptions.Item label="水温">
                {data.water_temp_c === null ? "—" : `${data.water_temp_c.toFixed(1)} °C`}
              </Descriptions.Item>
              <Descriptions.Item label="TDS">
                {data.tds_ppm === null ? (
                  "—"
                ) : (
                  <Space size={6}>
                    <Tag color={waterGrade(data.tds_ppm).color}>{waterGrade(data.tds_ppm).label}</Tag>
                    {data.tds_ppm} ppm
                  </Space>
                )}
              </Descriptions.Item>
              <Descriptions.Item label="浊度">
                {data.turbidity_ntu === null ? "—" : `${data.turbidity_ntu.toFixed(1)} NTU`}
              </Descriptions.Item>
              <Descriptions.Item label="电量">
                {data.battery_pct === null ? (
                  "—"
                ) : (
                  <Tag color={batteryColor(data.battery_pct)}>{data.battery_pct}%</Tag>
                )}
              </Descriptions.Item>
              <Descriptions.Item label="距离">
                {data.distance_cm === null ? "—" : `${data.distance_cm.toFixed(1)} cm`}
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
            <Sparkline values={rssiValues} label="信号趋势" />
          </Card>
          <Card variant="borderless" title="水质趋势（最近心跳）" style={{ marginTop: 16 }}>
            <Row gutter={[16, 16]}>
              <Col xs={24} md={12}>
                <Space size={6} align="center">
                  <span className="muted" style={{ fontSize: 12 }}>TDS</span>
                  <span style={{ fontSize: 18, fontWeight: 600 }}>
                    {data.tds_ppm === null ? "—" : `${data.tds_ppm} ppm`}
                  </span>
                  {data.tds_ppm === null ? null : (
                    <Tag color={waterGrade(data.tds_ppm).color}>
                      {waterGrade(data.tds_ppm).label}
                    </Tag>
                  )}
                </Space>
                <Sparkline values={tdsValues} label="TDS 趋势" />
              </Col>
              <Col xs={24} md={12}>
                <Space size={6} align="center">
                  <span className="muted" style={{ fontSize: 12 }}>浊度</span>
                  <span style={{ fontSize: 18, fontWeight: 600 }}>
                    {data.turbidity_ntu === null
                      ? "—"
                      : `${data.turbidity_ntu.toFixed(1)} NTU`}
                  </span>
                </Space>
                <Sparkline values={turbidityValues} color="#F59E0B" label="浊度趋势" />
              </Col>
            </Row>
          </Card>
          <Card variant="borderless" title="今日业务数据" style={{ marginTop: 16 }}>
            <Row gutter={[16, 16]}>
              <Col xs={12} md={6}>
                <Statistic title="喝水" value={data.business.drink_count_today} suffix="次" />
                <span className="muted" style={{ fontSize: 12 }}>
                  {data.business.drink_ml_today} ml
                </span>
              </Col>
              <Col xs={12} md={6}>
                <Statistic title="坐姿抽查" value={data.business.posture_checks_today} suffix="次" />
                <span className="muted" style={{ fontSize: 12 }}>
                  坐姿良好 {data.business.posture_upright_today} · 均分 {data.business.posture_avg_score_today}
                </span>
              </Col>
              <Col xs={12} md={6}>
                <Statistic title="今日提醒" value={data.business.reminder_count_today} suffix="次" />
                <span className="muted" style={{ fontSize: 12 }}>
                  {data.business.last_reminder_at
                    ? `最近 ${formatRelative(data.business.last_reminder_at)} · ${
                        data.business.last_reminder_scene === "posture" ? "坐姿" : "喝水"
                      }`
                    : "还没提醒"}
                </span>
              </Col>
              <Col xs={12} md={6}>
                <Statistic
                  title="最近水质"
                  value={data.business.last_water_ppm ?? "—"}
                  suffix={data.business.last_water_ppm === null ? undefined : "ppm"}
                />
                <span className="muted" style={{ fontSize: 12 }}>
                  {data.business.last_water_at
                    ? formatRelative(data.business.last_water_at)
                    : "还没测量"}
                </span>
              </Col>
            </Row>
            <div style={{ marginTop: 16 }}>
              <div className="muted" style={{ fontSize: 12, marginBottom: 8 }}>
                最近业务事件
              </div>
              {data.recent_activity.length === 0 ? (
                <Empty description="暂无业务事件" image={Empty.PRESENTED_IMAGE_SIMPLE} />
              ) : (
                data.recent_activity.slice(0, 8).map((item) => (
                  <div
                    key={`${item.kind}-${item.at}-${item.title}`}
                    style={{
                      display: "flex",
                      gap: 8,
                      padding: "6px 0",
                      borderBottom: "1px dashed var(--brand-line)",
                    }}
                  >
                    <Tag>{activityKindLabel[item.kind] ?? item.kind}</Tag>
                    <span style={{ flex: 1 }}>{item.title}</span>
                    <span className="muted" style={{ fontSize: 12 }}>
                      {formatRelative(item.at)}
                    </span>
                  </div>
                ))
              )}
            </div>
          </Card>
        </Col>
        <Col xs={24} xl={10}>
          <Card variant="borderless" title="所有者与接入状态">
            <Descriptions column={1} size="small" colon={false}>
              <Descriptions.Item label="接入状态">
                <Tag color={provisioningColor(data.status)}>
                  {provisioningText(data.status)}
                </Tag>
              </Descriptions.Item>
              <Descriptions.Item label="所有者">
                {data.owner ? (
                  <Space size={8} wrap>
                    <span style={{ fontWeight: 600 }}>
                      {data.owner.display_name || data.owner.email}
                    </span>
                    <span className="muted mono">{data.owner.email}</span>
                  </Space>
                ) : (
                  <Tag>未绑定</Tag>
                )}
              </Descriptions.Item>
              <Descriptions.Item label="绑定时间">
                {data.owner ? formatDateTime(data.owner.bound_at) : "—"}
              </Descriptions.Item>
              <Descriptions.Item label="烧录时间">
                {data.provisioned_at ? formatDateTime(data.provisioned_at) : "—"}
              </Descriptions.Item>
              <Descriptions.Item label="激活时间">
                {data.activated_at ? formatDateTime(data.activated_at) : "—"}
              </Descriptions.Item>
              <Descriptions.Item label="认领方式">
                {data.claim_required ? (
                  <span className="muted">
                    邮件认领码（设备联网后由用户在 App 申请，后台不展示明文）
                  </span>
                ) : data.bind_code ? (
                  <Space size={8} wrap>
                    <Typography.Text code copyable className="mono">
                      {data.bind_code}
                    </Typography.Text>
                    <span className="muted" style={{ fontSize: 12 }}>
                      {data.bind_code_set_at
                        ? `生成于 ${formatDateTime(data.bind_code_set_at)}`
                        : ""}
                    </span>
                  </Space>
                ) : (
                  <span className="muted">—</span>
                )}
              </Descriptions.Item>
            </Descriptions>
            <Space style={{ marginTop: 8 }} wrap>
              {data.claim_required ? (
                <Button
                  size="small"
                  icon={<KeyOutlined />}
                  disabled={!!data.owner || data.status !== "active"}
                  onClick={() => setResendOpen(true)}
                >
                  重发认领码
                </Button>
              ) : (
                <Popconfirm
                  title="轮换绑定码？"
                  description="旧绑定码立即失效，已绑定的账号不受影响。"
                  okText="轮换"
                  cancelText="取消"
                  onConfirm={() => rotateCode.mutate()}
                >
                  <Button
                    size="small"
                    icon={<KeyOutlined />}
                    loading={rotateCode.isPending}
                  >
                    轮换绑定码
                  </Button>
                </Popconfirm>
              )}
              {(data.status === "disabled" || data.status === "retired") ? (
                <Tag color="red">已停用</Tag>
              ) : (
                <Popconfirm
                  title="吊销这台设备？"
                  description="dynsec 客户端会被禁用，设备将无法再连接；此操作不可自动恢复。"
                  okText="吊销"
                  cancelText="取消"
                  okButtonProps={{ danger: true }}
                  onConfirm={() => revokeDevice.mutate()}
                >
                  <Button size="small" danger loading={revokeDevice.isPending}>
                    吊销设备
                  </Button>
                </Popconfirm>
              )}
            </Space>
            <div className="muted" style={{ fontSize: 12, marginTop: 8 }}>
              {data.claim_required
                ? "设备联网并 active 后，用户在 App 输入设备 ID 申请认领码；码只发到账号邮箱，绑定成功即作废。"
                : "旧设备仍使用绑定码：App 添加设备时输入设备 ID 与绑定码，绑定成功后自动轮换。"}
            </div>
          </Card>
          <Card variant="borderless" title="最近事件" style={{ marginTop: 16 }}>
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
          scroll={{ x: 1100 }}
          locale={{ emptyText: "还没有心跳" }}
        />
      </Card>

      <Modal
        title="重发认领码"
        open={resendOpen}
        onCancel={() => setResendOpen(false)}
        onOk={() => resendClaim.mutate(resendEmail.trim())}
        confirmLoading={resendClaim.isPending}
        okText="发送"
        cancelText="取消"
        okButtonProps={{ disabled: !resendEmail.trim() }}
      >
        <p className="muted" style={{ marginTop: 0 }}>
          认领码会发到该邮箱，10 分钟内有效。请先与用户核实身份，后台不会展示明文。
        </p>
        <Input
          placeholder="用户邮箱"
          value={resendEmail}
          onChange={(event) => setResendEmail(event.target.value)}
        />
      </Modal>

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
