"use client";

import {
  CheckOutlined,
  CloseOutlined,
  CodeOutlined,
  PlusOutlined,
  ReloadOutlined,
} from "@ant-design/icons";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Alert,
  App,
  Button,
  Card,
  Descriptions,
  Form,
  Input,
  Modal,
  Popconfirm,
  Select,
  Skeleton,
  Space,
  Table,
  Tag,
  Tooltip,
  Typography,
} from "antd";
import type { ColumnsType } from "antd/es/table";
import Link from "next/link";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { apiGet, apiPost } from "@/lib/api";
import {
  deviceProvisioningColor,
  deviceProvisioningText,
  formatDateTime,
  formatRelative,
  modelLabel,
  provisioningTaskColor,
  provisioningTaskText,
  stationStatusColor,
  stationStatusText,
} from "@/lib/format";
import type {
  OnboardingInfo,
  Page,
  ProvisioningTask,
  ProvisioningTaskCreated,
  Station,
} from "@/lib/types";

const MODEL_OPTIONS = [
  { value: "smart-bottle-s3", label: "带摄像头一体板（旧款 · smart-bottle-s3）" },
  { value: "bottle-v2", label: "不带摄像头主控板（新款 · bottle-v2）" },
  { value: "camera-v1", label: "独立摄像头板（camera-v1）" },
];

/** 新设备默认 ID：sb- + 8 位随机十六进制；可手工改成标签上的 ID。 */
function newDeviceId(): string {
  const bytes = new Uint8Array(4);
  globalThis.crypto.getRandomValues(bytes);
  const suffix = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
  return `sb-${suffix}`;
}

const TASK_STATUS_OPTIONS = [
  { value: "pending", label: "待烧录" },
  { value: "fetched", label: "工位已拉取" },
  { value: "success", label: "烧录成功" },
  { value: "failed", label: "烧录失败" },
];

type CreateTaskValues = {
  device_id: string;
  name?: string;
  model: string;
  firmware_version?: string;
  wifi_ssid?: string;
  wifi_pass?: string;
};

type CommandTarget = {
  taskId: string;
  deviceId: string;
};

export default function OnboardingPage() {
  const { message } = App.useApp();
  const queryClient = useQueryClient();
  const [form] = Form.useForm<CreateTaskValues>();
  const [createOpen, setCreateOpen] = useState(false);
  const [suggestedDeviceId, setSuggestedDeviceId] = useState("");
  const [commandTarget, setCommandTarget] = useState<CommandTarget | null>(null);
  const [taskStatus, setTaskStatus] = useState<string | undefined>();
  const [taskQ, setTaskQ] = useState("");
  const [taskPage, setTaskPage] = useState(1);
  const [taskPageSize, setTaskPageSize] = useState(20);

  const onboarding = useQuery({
    queryKey: ["onboarding"],
    queryFn: () => apiGet<OnboardingInfo>("/api/v1/admin/device-onboarding"),
  });

  const taskParams = new URLSearchParams({
    page: String(taskPage),
    page_size: String(taskPageSize),
  });
  if (taskStatus) taskParams.set("status", taskStatus);
  if (taskQ.trim()) taskParams.set("q", taskQ.trim());

  const tasks = useQuery({
    queryKey: ["provisioning-tasks", taskStatus, taskQ, taskPage, taskPageSize],
    queryFn: () =>
      apiGet<Page<ProvisioningTask>>(
        `/api/v1/admin/provisioning/tasks?${taskParams.toString()}`,
      ),
    refetchInterval: 5000,
    placeholderData: (previous) => previous,
  });

  const stations = useQuery({
    queryKey: ["stations"],
    queryFn: () => apiGet<Station[]>("/api/v1/admin/provisioning/stations"),
    refetchInterval: 4000,
  });

  const approveStation = useMutation({
    mutationFn: (stationId: string) =>
      apiPost<Station>(
        `/api/v1/admin/provisioning/stations/${encodeURIComponent(stationId)}/approve`,
        {},
      ),
    onSuccess: (station) => {
      message.success(`已同意工位配对：${station.name}`);
      queryClient.invalidateQueries({ queryKey: ["stations"] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const denyStation = useMutation({
    mutationFn: (stationId: string) =>
      apiPost<Station>(
        `/api/v1/admin/provisioning/stations/${encodeURIComponent(stationId)}/deny`,
        {},
      ),
    onSuccess: (station) => {
      message.success(`已拒绝工位配对：${station.name}`);
      queryClient.invalidateQueries({ queryKey: ["stations"] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const revokeStation = useMutation({
    mutationFn: (stationId: string) =>
      apiPost<Station>(
        `/api/v1/admin/provisioning/stations/${encodeURIComponent(stationId)}/revoke`,
        {},
      ),
    onSuccess: (station) => {
      message.success(`已吊销工位：${station.name}`);
      queryClient.invalidateQueries({ queryKey: ["stations"] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const createTask = useMutation({
    mutationFn: (values: CreateTaskValues) =>
      apiPost<ProvisioningTaskCreated>("/api/v1/admin/provisioning/tasks", {
        device_id: values.device_id.trim().toLowerCase(),
        name: values.name?.trim() || undefined,
        model: values.model,
        firmware_version: values.firmware_version?.trim() || undefined,
        wifi_ssid: values.wifi_ssid?.trim() || undefined,
        wifi_pass: values.wifi_pass || undefined,
      }),
    onSuccess: (created) => {
      message.success(`接入任务已创建：${created.device_id}`);
      setCreateOpen(false);
      form.resetFields();
      setCommandTarget({
        taskId: created.task_id,
        deviceId: created.device_id,
      });
      queryClient.invalidateQueries({ queryKey: ["provisioning-tasks"] });
      queryClient.invalidateQueries({ queryKey: ["devices"] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const submitCreate = async () => {
    try {
      const values = await form.validateFields();
      createTask.mutate(values);
    } catch {
      // 表单错误已在字段下方展示。
    }
  };

  const regenerateDeviceId = () => {
    const next = newDeviceId();
    setSuggestedDeviceId(next);
    form.setFieldsValue({ device_id: next });
  };

  const commandTargetText = commandTarget
    ? `python3 tools/provision/flash_device.py --task-id ${commandTarget.taskId}${
        onboarding.data?.api_base ? ` --api-base ${onboarding.data.api_base}` : ""
      }`
    : "";

  const taskColumns: ColumnsType<ProvisioningTask> = [
    {
      title: "任务",
      dataIndex: "task_id",
      width: 150,
      render: (value: string) => (
        <Tooltip title={value}>
          <Typography.Text className="mono" copyable={{ text: value }}>
            {value.slice(0, 8)}…
          </Typography.Text>
        </Tooltip>
      ),
    },
    {
      title: "设备",
      key: "device",
      width: 210,
      render: (_, task) => (
        <div>
          <Link
            href={`/devices/${encodeURIComponent(task.device_id)}`}
            style={{ fontWeight: 600 }}
          >
            {task.device_name || task.device_id}
          </Link>
          <div className="muted mono" style={{ marginTop: 4 }}>
            {task.device_id}
          </div>
        </div>
      ),
    },
    {
      title: "型号",
      dataIndex: "model",
      width: 130,
      render: (value: string) => modelLabel(value),
    },
    {
      title: "任务状态",
      dataIndex: "status",
      width: 120,
      render: (value: string) => (
        <Tag color={provisioningTaskColor(value)}>
          {provisioningTaskText(value)}
        </Tag>
      ),
    },
    {
      title: "设备状态",
      dataIndex: "device_status",
      width: 130,
      render: (value: string | null) => (
        <Tag color={deviceProvisioningColor(value)}>
          {deviceProvisioningText(value)}
        </Tag>
      ),
    },
    {
      title: "固件",
      dataIndex: "fw_version",
      width: 90,
      render: (value: string | null) =>
        value ? <Tag color="blue">v{value}</Tag> : <span className="muted">—</span>,
    },
    {
      title: "工位",
      dataIndex: "station_id",
      width: 110,
      render: (value: string | null) => value || <span className="muted">—</span>,
    },
    {
      title: "创建时间",
      dataIndex: "created_at",
      width: 150,
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>
          <span>{formatRelative(value)}</span>
        </Tooltip>
      ),
    },
    {
      title: "烧录时间",
      dataIndex: "flashed_at",
      width: 150,
      render: (value: string | null) =>
        value ? (
          <Tooltip title={formatDateTime(value)}>
            <span>{formatRelative(value)}</span>
          </Tooltip>
        ) : (
          <span className="muted">—</span>
        ),
    },
    {
      title: "结果",
      key: "result",
      width: 180,
      render: (_, task) => {
        if (task.error) {
          return <Typography.Text type="danger">{task.error}</Typography.Text>;
        }
        if (task.firmware_sha256) {
          return (
            <Tooltip title={task.firmware_sha256}>
              <span className="mono">{task.firmware_sha256.slice(0, 12)}…</span>
            </Tooltip>
          );
        }
        return <span className="muted">—</span>;
      },
    },
    {
      title: "操作",
      key: "actions",
      fixed: "right",
      width: 120,
      render: (_, task) => (
        <Button
          type="link"
          size="small"
          icon={<CodeOutlined />}
          onClick={() =>
            setCommandTarget({
              taskId: task.task_id,
              deviceId: task.device_id,
            })
          }
        >
          烧录命令
        </Button>
      ),
    },
  ];

  const pendingStations = (stations.data ?? []).filter(
    (station) => station.status === "pending",
  );

  const stationColumns: ColumnsType<Station> = [
    {
      title: "工位",
      key: "name",
      width: 220,
      render: (_, station) => (
        <div>
          <div style={{ fontWeight: 600 }}>{station.name}</div>
          <div className="muted mono" style={{ marginTop: 4, fontSize: 12 }}>
            {station.station_id.slice(0, 8)}…
          </div>
        </div>
      ),
    },
    {
      title: "状态",
      dataIndex: "status",
      width: 100,
      render: (value: string) => (
        <Tag color={stationStatusColor(value)}>{stationStatusText(value)}</Tag>
      ),
    },
    {
      title: "配对码",
      dataIndex: "user_code",
      width: 150,
      render: (value: string | null) =>
        value ? (
          <Typography.Text
            className="mono"
            strong
            style={{ fontSize: 16, letterSpacing: 1 }}
            copyable={{ text: value }}
          >
            {value}
          </Typography.Text>
        ) : (
          <span className="muted">—</span>
        ),
    },
    {
      title: "发起时间",
      dataIndex: "created_at",
      width: 150,
      render: (value: string) => (
        <Tooltip title={formatDateTime(value)}>
          <span>{formatRelative(value)}</span>
        </Tooltip>
      ),
    },
    {
      title: "最近使用",
      dataIndex: "last_used_at",
      width: 150,
      render: (value: string | null) =>
        value ? (
          <Tooltip title={formatDateTime(value)}>
            <span>{formatRelative(value)}</span>
          </Tooltip>
        ) : (
          <span className="muted">—</span>
        ),
    },
    {
      title: "操作",
      key: "actions",
      width: 190,
      render: (_, station) => {
        if (station.status === "pending") {
          return (
            <Space size={4}>
              <Button
                type="primary"
                size="small"
                icon={<CheckOutlined />}
                loading={
                  approveStation.isPending &&
                  approveStation.variables === station.station_id
                }
                onClick={() => approveStation.mutate(station.station_id)}
              >
                同意
              </Button>
              <Button
                size="small"
                icon={<CloseOutlined />}
                loading={
                  denyStation.isPending &&
                  denyStation.variables === station.station_id
                }
                onClick={() => denyStation.mutate(station.station_id)}
              >
                拒绝
              </Button>
            </Space>
          );
        }
        if (station.status === "active") {
          return (
            <Popconfirm
              title={`吊销工位「${station.name}」？`}
              description="吊销后该工位无法再拉取任务，需要重新配对。"
              okText="吊销"
              cancelText="取消"
              onConfirm={() => revokeStation.mutate(station.station_id)}
            >
              <Button danger size="small" type="link">
                吊销
              </Button>
            </Popconfirm>
          );
        }
        return <span className="muted">—</span>;
      },
    },
  ];

  const info = onboarding.data;

  return (
    <>
      <PageHeader
        title="设备接入"
        subtitle="后台预建一机一密 → 工位烧录 → 用户 BLE 配网 → 设备激活 → 邮件认领码绑定"
        extra={
          <Button
            type="primary"
            icon={<PlusOutlined />}
            onClick={() => {
              setSuggestedDeviceId(newDeviceId());
              setCreateOpen(true);
            }}
          >
            新建设备接入任务
          </Button>
        }
      />

      <Card
        variant="borderless"
        title="接入任务"
        extra={
          <Space>
            <span className="muted" style={{ fontSize: 13 }}>
              共 {tasks.data?.total ?? 0} 个
            </span>
            <Button icon={<ReloadOutlined />} onClick={() => tasks.refetch()}>
              刷新
            </Button>
          </Space>
        }
      >
        <Space wrap style={{ marginBottom: 16 }}>
          <Input.Search
            allowClear
            placeholder="搜索设备 ID 或任务 ID"
            style={{ width: 280 }}
            onSearch={(value) => {
              setTaskQ(value);
              setTaskPage(1);
            }}
          />
          <Select
            allowClear
            value={taskStatus}
            placeholder="全部任务状态"
            style={{ width: 160 }}
            onChange={(value) => {
              setTaskStatus(value);
              setTaskPage(1);
            }}
            options={TASK_STATUS_OPTIONS}
          />
        </Space>

        {tasks.error ? (
          <Alert
            type="error"
            showIcon
            title="接入任务加载失败"
            description={
              tasks.error instanceof Error ? tasks.error.message : "请稍后重试"
            }
            action={<Button onClick={() => tasks.refetch()}>重试</Button>}
            style={{ marginBottom: 16 }}
          />
        ) : null}

        <Table<ProvisioningTask>
          rowKey="task_id"
          size="small"
          columns={taskColumns}
          dataSource={tasks.data?.items ?? []}
          loading={tasks.isLoading}
          scroll={{ x: 1450 }}
          pagination={{
            current: taskPage,
            pageSize: taskPageSize,
            total: tasks.data?.total ?? 0,
            showSizeChanger: true,
            showTotal: (total) => `共 ${total} 个接入任务`,
            onChange: (nextPage, nextSize) => {
              setTaskPage(nextPage);
              setTaskPageSize(nextSize);
            },
          }}
          locale={{
            emptyText:
              "还没有接入任务。点右上角「新建设备接入任务」，后台会生成一机一密并创建 dynsec 客户端。",
          }}
        />
      </Card>

      <Card
        variant="borderless"
        title="工位"
        style={{ marginTop: 16 }}
        extra={
          <Space>
            {pendingStations.length > 0 ? (
              <Tag color="gold">{pendingStations.length} 个配对请求待确认</Tag>
            ) : null}
            <span className="muted" style={{ fontSize: 13 }}>
              共 {stations.data?.length ?? 0} 个
            </span>
            <Button icon={<ReloadOutlined />} onClick={() => stations.refetch()}>
              刷新
            </Button>
          </Space>
        }
      >
        <Alert
          type="info"
          showIcon
          title="工位首次使用时自动配对，无需手工配置密钥"
          description="在工位电脑执行烧录命令时，命令行会显示配对码；这里出现请求后点「同意」，命令行会自动保存凭证并继续。每台工位一把独立令牌，可随时吊销。"
          style={{ marginBottom: 16 }}
        />
        {stations.error ? (
          <Alert
            type="error"
            showIcon
            title="工位列表加载失败"
            description={
              stations.error instanceof Error
                ? stations.error.message
                : "请稍后重试"
            }
            style={{ marginBottom: 16 }}
          />
        ) : null}
        <Table<Station>
          rowKey="station_id"
          size="small"
          columns={stationColumns}
          dataSource={stations.data ?? []}
          loading={stations.isLoading}
          pagination={false}
          locale={{
            emptyText:
              "还没有工位。在烧录电脑上执行 flash_device.py，命令行会显示配对码并发起配对请求。",
          }}
        />
      </Card>

      <div style={{ margin: "24px 0 12px", fontSize: 16, fontWeight: 800 }}>
        接入参数与流程说明
      </div>

      {onboarding.isLoading ? (
        <Skeleton active paragraph={{ rows: 8 }} />
      ) : onboarding.error || !info ? (
        <Alert
          type="error"
          showIcon
          title="接入信息加载失败"
          description={
            onboarding.error instanceof Error
              ? onboarding.error.message
              : "请稍后重试"
          }
        />
      ) : (
        <>
          <Alert
            type="warning"
            showIcon
            title="设备使用一机一密 MQTT 凭证"
            description="用户名 = device_id，密码由 tools/provision 烧录时写入设备 NVS；后台不展示密码，也不提供共享设备账号。"
            style={{ marginBottom: 16 }}
          />

          <Card variant="borderless" title="MQTT 接入信息">
            <Descriptions column={2} size="small" bordered>
              <Descriptions.Item label="Host">{info.mqtt_host}</Descriptions.Item>
              <Descriptions.Item label="Port">{info.mqtt_port}</Descriptions.Item>
              <Descriptions.Item label="用户名">device_id（每设备独立）</Descriptions.Item>
              <Descriptions.Item label="首批型号">
                <Tag color="blue">{info.provisioning_model}</Tag>
              </Descriptions.Item>
              <Descriptions.Item label="Topic 前缀">
                <span className="mono">{info.topic_prefix}</span>
              </Descriptions.Item>
              <Descriptions.Item label="认证方式" span={2}>
                {info.mqtt_auth}
              </Descriptions.Item>
              <Descriptions.Item label="MQTT over WebSocket" span={2}>
                <Typography.Text className="mono" copyable={{ text: info.mqtt_ws_url }}>
                  {info.mqtt_ws_url}
                </Typography.Text>
                <span className="muted" style={{ marginLeft: 8 }}>
                  path {info.mqtt_ws_path}
                </span>
              </Descriptions.Item>
            </Descriptions>
            <div className="muted" style={{ fontSize: 13, marginTop: 12 }}>
              TCP 1883 被网络或安全组拦截时，设备可改用 WebSocket 入口；账号、ACL 与 Topic 完全一致。
            </div>
          </Card>

          <Card variant="borderless" title="App 接入" style={{ marginTop: 16 }}>
            <Descriptions column={2} size="small" bordered>
              <Descriptions.Item label="App API" span={2}>
                <Typography.Text className="mono" copyable={{ text: info.app_api_base }}>
                  {info.app_api_base}
                </Typography.Text>
              </Descriptions.Item>
              <Descriptions.Item label="MQTT over WebSocket" span={2}>
                <Typography.Text className="mono" copyable={{ text: info.app_mqtt_ws_url }}>
                  {info.app_mqtt_ws_url}
                </Typography.Text>
              </Descriptions.Item>
              <Descriptions.Item label="登录方式" span={2}>
                {info.app_auth}
              </Descriptions.Item>
              <Descriptions.Item label="设备绑定">
                <Tag color={info.app_bind_required ? "blue" : "default"}>
                  {info.app_bind_required ? "邮件认领码（旧设备绑定码）" : "无需绑定"}
                </Tag>
              </Descriptions.Item>
              <Descriptions.Item label="App state topic" span={2}>
                <Typography.Text className="mono" copyable={{ text: info.app_state_topic }}>
                  {info.app_state_topic}
                </Typography.Text>
              </Descriptions.Item>
            </Descriptions>
            <div className="muted" style={{ fontSize: 13, marginTop: 12 }}>
              App 用户登录后获得自己的 Bearer token 与 MQTT 凭证，MQTT 只能订阅{" "}
              <span className="mono">u/&lt;自己的 user_id&gt;/#</span>。新设备联网激活后，用户在 App 申请邮件认领码；旧设备仍由管理员在设备详情页提供绑定码。密码与
              token 只放在服务器 <span className="mono">deploy/.env</span>，本页不展示。Flutter 用
              <span className="mono"> --dart-define=API_HOST=... --dart-define=API_PORT=... </span> 联调。
            </div>
          </Card>

          <Card variant="borderless" title="Topic 模板" style={{ marginTop: 16 }}>
            <Table
              rowKey="key"
              size="small"
              pagination={false}
              dataSource={Object.entries(info.topics).map(([key, topic]) => ({
                key,
                topic,
              }))}
              columns={[
                { title: "用途", dataIndex: "key", width: 150 },
                {
                  title: "Topic",
                  dataIndex: "topic",
                  render: (value: string) => (
                    <Space>
                      <Typography.Text className="mono" copyable={{ text: value }}>
                        {value}
                      </Typography.Text>
                    </Space>
                  ),
                },
              ]}
            />
          </Card>

          <Card variant="borderless" title="真机接入流程" style={{ marginTop: 16 }}>
            <ol style={{ margin: 0, paddingLeft: 20, lineHeight: 2 }}>
              <li>
                后台：本页「新建设备接入任务」，生成一机一密、ProvisioningTask 与 dynsec 客户端。
              </li>
              <li>
                烧录：工位执行{" "}
                <span className="mono">
                  python3 tools/provision/flash_device.py --task-id &lt;task_id&gt;
                </span>
                ，把身份写入 NVS（device_id、MQTT 凭证、api_base、激活 token）。
              </li>
              <li>用户：App 输入设备 ID，通过 BLE 写入 2.4G WiFi。</li>
              <li>
                激活：设备联网后调用{" "}
                <Typography.Text className="mono" copyable={{ text: info.activation_api }}>
                  {info.activation_api}
                </Typography.Text>
                。
              </li>
              <li>认领：用户在 App 申请邮件认领码并完成绑定。</li>
            </ol>
            <div className="muted" style={{ fontSize: 13, marginTop: 12 }}>
              首批型号 <span className="mono">{info.provisioning_model}</span>（喝一杯水）。完整命令与排障见
              <span className="mono"> docs/device-management/provisioning.md</span>。
            </div>
          </Card>

          <Card variant="borderless" title="设备生命周期" style={{ marginTop: 16 }}>
            <ol style={{ margin: 0, paddingLeft: 20, lineHeight: 2 }}>
              <li>后台预建设备与 MQTT 一机一密（ProvisioningTask）。</li>
              <li>产线烧录 NVS；用户 BLE 配网写入 WiFi。</li>
              <li>设备联网后调用激活接口，状态 pending → active。</li>
              <li>用户邮件认领码绑定，状态 active → bound。</li>
              <li>直连 MQTT 的型号后续上报 heartbeat/status，并支持 OTA 下载与回报。</li>
            </ol>
            <Space style={{ marginTop: 12 }}>
              <Tag color="blue">一机一密</Tag>
              <Tag>BLE 配网</Tag>
              <Tag>邮件认领码</Tag>
            </Space>
          </Card>
        </>
      )}

      <Modal
        title="新建设备接入任务"
        open={createOpen}
        onOk={submitCreate}
        okText="创建任务"
        cancelText="取消"
        confirmLoading={createTask.isPending}
        onCancel={() => {
          if (!createTask.isPending) setCreateOpen(false);
        }}
        destroyOnHidden
        width={560}
      >
        <Alert
          type="info"
          showIcon
          title="创建后生成一机一密与烧录任务"
          description="设备 ID 同时作为 MQTT 用户名。认领码不在这里生成；设备激活后由用户在 App 申请并发送到账号邮箱。"
          style={{ marginBottom: 16 }}
        />
        <Form
          form={form}
          layout="vertical"
          initialValues={{ device_id: suggestedDeviceId }}
        >
          <Form.Item
            name="device_id"
            label="设备 ID"
            extra={
              <span>
                已自动生成，可直接使用或改成标签上的 ID。整片烧录时会写入设备 NVS，App
                通过蓝牙自动识别，用户不用手填。
                <Button
                  type="link"
                  size="small"
                  style={{ paddingInline: 4, height: "auto" }}
                  onClick={regenerateDeviceId}
                >
                  重新生成
                </Button>
              </span>
            }
            normalize={(value: string) => value.toLowerCase().trim()}
            rules={[
              { required: true, message: "请输入设备 ID" },
              {
                pattern: /^[a-z0-9][a-z0-9_-]{2,63}$/,
                message: "3-64 位小写字母、数字、下划线或中划线",
              },
            ]}
          >
            <Input placeholder="例如 sb-1a2b3c4d" autoComplete="off" />
          </Form.Item>
          <Form.Item name="name" label="设备名称（可选）">
            <Input placeholder="例如 客厅水杯" maxLength={128} />
          </Form.Item>
          <Form.Item
            name="model"
            label="设备型号"
            rules={[{ required: true, message: "请选择设备型号" }]}
          >
            <Select
              options={MODEL_OPTIONS}
              placeholder="请选择硬件版本（带摄像头 / 不带摄像头 / 独立摄像头）"
            />
          </Form.Item>
          <Form.Item name="firmware_version" label="固件版本（可选）">
            <Input placeholder="例如 1.0.0" maxLength={32} />
          </Form.Item>
          <Form.Item
            name="wifi_ssid"
            label="预写 WiFi SSID（可选）"
            extra="留空则用户通过 App BLE 配网写入。"
          >
            <Input placeholder="工位/实验室 WiFi" maxLength={64} autoComplete="off" />
          </Form.Item>
          <Form.Item name="wifi_pass" label="预写 WiFi 密码（可选）">
            <Input.Password
              placeholder="开放网络留空"
              maxLength={64}
              autoComplete="new-password"
            />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title="下一步：工位烧录"
        open={!!commandTarget}
        onCancel={() => setCommandTarget(null)}
        footer={<Button onClick={() => setCommandTarget(null)}>知道了</Button>}
        width={640}
      >
        {commandTarget ? (
          <>
            <Alert
              type="info"
              showIcon
              title="在工位机执行"
              description="工位拉取任务后状态变为「工位已拉取」，烧录成功回传后变为「烧录成功」并自动记录固件版本与 SHA-256。"
              style={{ marginBottom: 16 }}
            />
            <Descriptions column={1} size="small" bordered>
              <Descriptions.Item label="任务 ID">
                <Typography.Text
                  className="mono"
                  copyable={{ text: commandTarget.taskId }}
                >
                  {commandTarget.taskId}
                </Typography.Text>
              </Descriptions.Item>
              <Descriptions.Item label="设备 ID">
                <Typography.Text
                  className="mono"
                  copyable={{ text: commandTarget.deviceId }}
                >
                  {commandTarget.deviceId}
                </Typography.Text>
              </Descriptions.Item>
            </Descriptions>
            <div style={{ margin: "16px 0 8px", fontWeight: 600 }}>烧录命令</div>
            <Typography.Paragraph
              copyable={{ text: commandTargetText }}
              className="mono"
              style={{
                background: "#0f172a",
                borderRadius: 8,
                color: "#e2e8f0",
                marginBottom: 12,
                padding: 12,
                whiteSpace: "pre-wrap",
              }}
            >
              {commandTargetText}
            </Typography.Paragraph>
            <div className="muted" style={{ fontSize: 13 }}>
              首次运行时命令行会显示配对码，在本页「工位」中点击「同意」即可，凭证自动保存到{" "}
              <span className="mono">~/.config/smart-bottle/station.toml</span>
              ，无需手工配置密钥。首次烧录前请确认已做 16 MB 整片备份；串口默认自动识别。
            </div>
          </>
        ) : null}
      </Modal>
    </>
  );
}
