"use client";

import {
  ArrowLeftOutlined,
  CameraOutlined,
  DisconnectOutlined,
  EditOutlined,
  KeyOutlined,
  ReloadOutlined,
  RocketOutlined,
  SaveOutlined,
} from "@ant-design/icons";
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
  Select,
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
import { useMemo, useState } from "react";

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
import type { BindCode, Device, DeviceDetail, Heartbeat, Page, TaskBrief } from "@/lib/types";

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

function cameraOptionLabel(camera: Device, isCurrent: boolean) {
  const onlineText = camera.online ? "在线" : "离线";
  const firmwareText = camera.fw_version ? ` · v${camera.fw_version}` : "";
  return `${camera.name}（${camera.id}）· ${onlineText}${firmwareText}${
    isCurrent ? " · 当前关联" : ""
  }`;
}

/** 主设备的「摄像头」卡片：展示已关联摄像头，并支持关联 / 解除关联 camera-v1 设备。 */
function CameraCard({
  device,
  deviceId,
  onChanged,
}: {
  device: DeviceDetail;
  deviceId: string;
  onChanged?: () => void;
}) {
  const { message } = App.useApp();
  const queryClient = useQueryClient();
  const currentCamera = device.camera ?? null;
  const currentCameraId = device.camera_device_id ?? currentCamera?.id ?? undefined;
  // null 表示未手动改选（跟随服务端当前关联）；非 null 表示用户当前的选择。
  const [selection, setSelection] = useState<{ cameraId: string | undefined } | null>(null);
  const selectedCameraId = selection ? selection.cameraId : currentCameraId;
  const dirty = selectedCameraId !== currentCameraId;

  const cameras = useQuery({
    queryKey: ["camera-candidates", deviceId],
    queryFn: () =>
      apiGet<Page<Device>>("/api/v1/admin/devices?model=camera-v1&page_size=100"),
    refetchInterval: 5000,
  });

  const allCameras = useMemo(() => cameras.data?.items ?? [], [cameras.data]);

  // 只列出未关联其它主设备的 camera-v1 设备；当前已关联到本设备的保留可选。
  const candidates = useMemo(
    () =>
      allCameras.filter(
        (item) =>
          item.id !== deviceId &&
          ((item.linked_main_device_id ?? null) === null ||
            item.linked_main_device_id === deviceId),
      ),
    [allCameras, deviceId],
  );

  // 当前关联与用户已选但已不可用的摄像头也保留在选项中，避免下拉框显示裸 ID。
  const options = useMemo(() => {
    const list: { value: string; label: string; disabled?: boolean }[] = candidates.map(
      (camera) => ({
        value: camera.id,
        label: cameraOptionLabel(camera, camera.id === currentCameraId),
      }),
    );
    const has = (id: string) => list.some((option) => option.value === id);
    if (currentCamera) {
      if (!has(currentCamera.id)) {
        list.push({ value: currentCamera.id, label: cameraOptionLabel(currentCamera, true) });
      }
    } else if (currentCameraId && !has(currentCameraId)) {
      list.push({
        value: currentCameraId,
        label: `摄像头 ${currentCameraId}（信息缺失）`,
        disabled: true,
      });
    }
    if (selectedCameraId && selectedCameraId !== currentCameraId && !has(selectedCameraId)) {
      const selected = allCameras.find((camera) => camera.id === selectedCameraId);
      list.push(
        selected
          ? {
              value: selected.id,
              label: `${selected.name}（${selected.id}）· 当前不可用`,
              disabled: true,
            }
          : {
              value: selectedCameraId,
              label: `摄像头 ${selectedCameraId}（不可用）`,
              disabled: true,
            },
      );
    }
    return list;
  }, [allCameras, candidates, currentCamera, currentCameraId, selectedCameraId]);

  const selectedUnavailable =
    !!selectedCameraId &&
    selectedCameraId !== currentCameraId &&
    !candidates.some((camera) => camera.id === selectedCameraId);

  const linkCamera = useMutation({
    mutationFn: (cameraId: string | null) =>
      apiPatch<Device>(`/api/v1/admin/devices/${encodeURIComponent(deviceId)}`, {
        camera_device_id: cameraId,
      }),
    onSuccess: (_result, cameraId) => {
      message.success(cameraId ? "摄像头关联已保存" : "已解除摄像头关联");
      setSelection(null);
      queryClient.invalidateQueries({ queryKey: ["device", deviceId] });
      queryClient.invalidateQueries({ queryKey: ["devices"] });
      queryClient.invalidateQueries({ queryKey: ["camera-candidates"] });
      onChanged?.();
    },
    onError: (error: Error) => {
      // 后端 detail（例如目标不是 camera-v1、已被其它主设备关联、不能关联自己）直接展示。
      message.error(error.message);
      queryClient.invalidateQueries({ queryKey: ["camera-candidates"] });
    },
  });

  const saving =
    linkCamera.isPending && typeof linkCamera.variables === "string" && !!linkCamera.variables;
  const unlinking = linkCamera.isPending && linkCamera.variables === null;
  const noAvailableCamera = !cameras.isLoading && !cameras.error && candidates.length === 0;

  return (
    <Card
      variant="borderless"
      title={
        <Space size={8}>
          <CameraOutlined />
          摄像头
        </Space>
      }
    >
      {currentCamera ? (
        <Descriptions column={1} size="small" colon={false}>
          <Descriptions.Item label="已关联摄像头">
            <Space size={8} wrap>
              <StatusDot online={currentCamera.online} />
              <Link
                href={`/devices/${encodeURIComponent(currentCamera.id)}`}
                style={{ fontWeight: 600 }}
              >
                {currentCamera.name}
              </Link>
              <Tag color={currentCamera.online ? "success" : "default"}>
                {currentCamera.online ? "在线" : "离线"}
              </Tag>
            </Space>
          </Descriptions.Item>
          <Descriptions.Item label="设备 ID">
            <span className="mono">{currentCamera.id}</span>
          </Descriptions.Item>
          <Descriptions.Item label="固件版本">
            {currentCamera.fw_version ? `v${currentCamera.fw_version}` : "—"}
          </Descriptions.Item>
          <Descriptions.Item label="IP 地址">
            {currentCamera.ip_address || "—"}
          </Descriptions.Item>
          <Descriptions.Item label="最近心跳">
            {formatRelative(currentCamera.last_heartbeat_at)}
          </Descriptions.Item>
        </Descriptions>
      ) : currentCameraId ? (
        <Alert
          type="warning"
          showIcon
          title="已关联的摄像头信息缺失"
          description={`当前记录关联的摄像头 ${currentCameraId} 不存在或已删除，请重新选择可用摄像头或解除关联。`}
          style={{ marginBottom: 12 }}
        />
      ) : (
        <div className="muted" style={{ fontSize: 13, marginBottom: 12 }}>
          尚未关联摄像头。请先烧录并上线独立摄像头，再在下方选择关联；未关联时 App
          实时画面仍使用主设备自身摄像头（一体板）。
        </div>
      )}

      {cameras.error ? (
        <Alert
          type="error"
          showIcon
          title="摄像头候选列表加载失败"
          description={
            cameras.error instanceof Error ? cameras.error.message : "请稍后重试"
          }
          action={
            <Button size="small" onClick={() => cameras.refetch()}>
              重试
            </Button>
          }
          style={{ marginBottom: 12 }}
        />
      ) : null}

      {noAvailableCamera && !currentCamera ? (
        <Alert
          type="info"
          showIcon
          title="暂无可关联的摄像头设备"
          description={
            <span>
              还没有未关联的 camera-v1 设备。请先到
              <Link href="/onboarding">「设备接入」</Link>
              创建独立摄像头任务并完成烧录上线；若已有摄像头，请先在其当前所属主设备上解除关联。
            </span>
          }
          style={{ marginBottom: 12 }}
        />
      ) : null}

      <div className="muted" style={{ fontSize: 12, marginBottom: 6 }}>
        关联摄像头
      </div>
      <Select
        showSearch
        allowClear
        optionFilterProp="label"
        style={{ width: "100%" }}
        placeholder={
          cameras.isLoading ? "正在加载摄像头…" : "选择未关联的独立摄像头（camera-v1）"
        }
        loading={cameras.isLoading}
        value={selectedCameraId}
        options={options}
        onChange={(value) =>
          setSelection({ cameraId: value ?? undefined })
        }
        notFoundContent={
          cameras.isLoading
            ? "正在加载…"
            : cameras.error
              ? "加载失败"
              : "暂无可选摄像头"
        }
      />
      <div className="muted" style={{ fontSize: 12, marginTop: 6 }}>
        仅列出未关联其它主设备的 camera-v1 设备；一台摄像头只能关联一台主设备。
        {currentCameraId ? "当前已关联的摄像头保留可选。" : ""}
      </div>
      {selectedUnavailable ? (
        <Alert
          type="warning"
          showIcon
          title="所选摄像头当前不可用"
          description="该摄像头可能已被其它主设备关联或已不在候选列表中。请重新选择可用摄像头；若确实需要它，请先在其所属主设备详情页解除关联。"
          style={{ marginTop: 12 }}
        />
      ) : null}

      <Space style={{ marginTop: 12 }} wrap>
        <Button
          type="primary"
          size="small"
          icon={<SaveOutlined />}
          loading={saving}
          disabled={
            !dirty ||
            !selectedCameraId ||
            selectedUnavailable ||
            unlinking
          }
          onClick={() => {
            if (!selectedCameraId || !dirty || selectedUnavailable) return;
            linkCamera.mutate(selectedCameraId);
          }}
        >
          保存
        </Button>
        {currentCameraId ? (
          <Popconfirm
            title="解除摄像头关联？"
            description="仅解除主设备与摄像头的关联，不会删除摄像头设备。"
            okText="解除"
            cancelText="取消"
            okButtonProps={{ danger: true }}
            onConfirm={() => linkCamera.mutate(null)}
          >
            <Button
              size="small"
              danger
              icon={<DisconnectOutlined />}
              loading={unlinking}
              disabled={saving}
            >
              解除关联
            </Button>
          </Popconfirm>
        ) : null}
      </Space>
      <div className="muted" style={{ fontSize: 12, marginTop: 8 }}>
        关联后 App 实时画面会改用该摄像头的 IP 取帧；重新关联会替换当前摄像头。
      </div>
    </Card>
  );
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
  const isCameraDevice = (data.hardware_model ?? data.model) === "camera-v1";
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
          {isCameraDevice ? (
            <Card
              variant="borderless"
              title={
                <Space size={8}>
                  <CameraOutlined />
                  摄像头
                </Space>
              }
            >
              <Alert
                type="info"
                showIcon
                title="独立摄像头设备"
                description="该设备是独立摄像头（camera-v1），请到水杯主设备详情页的「摄像头」卡片中关联或解除关联；摄像头不直接绑定 App 账号。"
              />
            </Card>
          ) : (
            <CameraCard
              device={data}
              deviceId={deviceId}
              onChanged={() => device.refetch()}
            />
          )}
          <Card variant="borderless" title="所有者与接入状态" style={{ marginTop: 16 }}>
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
                {isCameraDevice ? (
                  <span className="muted">不适用（独立摄像头不绑定 App 账号）</span>
                ) : data.claim_required ? (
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
              {isCameraDevice ? null : data.claim_required ? (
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
              {isCameraDevice
                ? "独立摄像头不绑定 App 账号；请到所属水杯主设备详情页的「摄像头」卡片关联或解除关联。"
                : data.claim_required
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
