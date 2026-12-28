"use client";

import { ArrowLeftOutlined, RocketOutlined } from "@ant-design/icons";
import { useMutation, useQuery } from "@tanstack/react-query";
import {
  Alert,
  App,
  Button,
  Card,
  Descriptions,
  Empty,
  Input,
  Radio,
  Skeleton,
  Space,
  Steps,
  Switch,
  Table,
  Tag,
  Typography,
} from "antd";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useEffect, useMemo, useRef, useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { StatusDot } from "@/components/StatusDot";
import { apiGet, apiPost } from "@/lib/api";
import { formatBytes, modelLabel } from "@/lib/format";
import type { Deployment, Device, Firmware, Page } from "@/lib/types";

function NewDeploymentWizard() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const { message } = App.useApp();
  const preselectDevice = searchParams.get("device_id");
  const preselectedRef = useRef(false);

  const [step, setStep] = useState(0);
  const [firmwareId, setFirmwareId] = useState<string>();
  const [targetType, setTargetType] = useState<"all" | "devices">("all");
  const [selectedDevices, setSelectedDevices] = useState<string[]>([]);
  const [onlineOnly, setOnlineOnly] = useState(false);
  const [excludeCurrent, setExcludeCurrent] = useState(true);
  const [name, setName] = useState("");

  const firmwares = useQuery({
    queryKey: ["wizard-firmwares"],
    queryFn: () => apiGet<Page<Firmware>>("/api/v1/admin/firmwares?page_size=100"),
  });

  const firmware = firmwares.data?.items.find((item) => item.id === firmwareId);

  const devices = useQuery({
    queryKey: ["wizard-devices", firmware?.model],
    enabled: Boolean(firmware),
    queryFn: () =>
      apiGet<Page<Device>>(
        `/api/v1/admin/devices?page_size=100&model=${encodeURIComponent(firmware?.model ?? "")}`,
      ),
  });

  const eligibleDevices = useMemo(() => {
    let items = devices.data?.items ?? [];
    if (onlineOnly) items = items.filter((item) => item.online);
    if (excludeCurrent) items = items.filter((item) => item.fw_version !== firmware?.version);
    return items;
  }, [devices.data, onlineOnly, excludeCurrent, firmware?.version]);

  useEffect(() => {
    if (preselectedRef.current) return;
    if (!firmware || !preselectDevice) return;
    const candidate = devices.data?.items.find(
      (item) =>
        item.id === preselectDevice &&
        (item.hardware_model ?? item.model) === firmware.model,
    );
    if (candidate) {
      preselectedRef.current = true;
      // This effect syncs an async query result into form state once.
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setTargetType("devices");
      setSelectedDevices([candidate.id]);
    }
  }, [devices.data, firmware, preselectDevice]);

  const create = useMutation({
    mutationFn: () =>
      apiPost<{ deployment: Deployment; skipped: string[] }>("/api/v1/admin/deployments", {
        name: name.trim() || undefined,
        firmware_id: firmwareId,
        target_type: targetType,
        device_ids: targetType === "devices" ? selectedDevices : undefined,
        online_only: onlineOnly,
        exclude_current_version: excludeCurrent,
      }),
    onSuccess: (result) => {
      if (result.skipped.length > 0) {
        message.warning(`已跳过 ${result.skipped.length} 台正在升级的设备`);
      }
      message.success("升级部署已创建");
      router.push(`/deployments/${result.deployment.id}`);
    },
    onError: (error: Error) => message.error(error.message),
  });

  const next = () => {
    if (step === 0 && !firmwareId) {
      message.warning("请选择固件");
      return;
    }
    if (step === 1 && targetType === "devices" && selectedDevices.length === 0) {
      message.warning("请选择目标设备");
      return;
    }
    setStep((value) => Math.min(2, value + 1));
  };

  const targetCount = targetType === "all" ? eligibleDevices.length : selectedDevices.length;

  return (
    <>
      <PageHeader
        title="新建升级"
        subtitle="三步选择固件与目标设备，确认后通过 MQTT 推送升级"
        extra={
          <Link href="/deployments">
            <Button icon={<ArrowLeftOutlined />}>返回部署</Button>
          </Link>
        }
      />

      <Card variant="borderless">
        <Steps
          current={step}
          items={[{ title: "选择固件" }, { title: "选择目标" }, { title: "确认下发" }]}
          style={{ marginBottom: 28 }}
        />

        {step === 0 ? (
          <div>
            {firmwares.isLoading ? <Skeleton active /> : null}
            {firmwares.data?.items.length === 0 ? (
              <Empty description="还没有固件">
                <Link href="/firmwares">
                  <Button type="primary">上传固件</Button>
                </Link>
              </Empty>
            ) : (
              <Radio.Group
                value={firmwareId}
                onChange={(event) => {
                  setFirmwareId(event.target.value);
                  setSelectedDevices([]);
                }}
                style={{ width: "100%" }}
              >
                <Space orientation="vertical" style={{ width: "100%" }}>
                  {firmwares.data?.items.map((item) => (
                    <Card
                      key={item.id}
                      size="small"
                      style={{
                        borderColor: item.id === firmwareId ? "#2F6BFF" : undefined,
                      }}
                    >
                      <Radio value={item.id} style={{ width: "100%" }}>
                        <Space wrap size={12}>
                          <Typography.Text strong>v{item.version}</Typography.Text>
                          <Tag>{modelLabel(item.model)}</Tag>
                          <span className="muted">{formatBytes(item.size_bytes)}</span>
                          <span className="muted mono">SHA {item.sha256.slice(0, 10)}…</span>
                        </Space>
                      </Radio>
                    </Card>
                  ))}
                </Space>
              </Radio.Group>
            )}
          </div>
        ) : null}

        {step === 1 ? (
          <div>
            {firmware ? (
              <Alert
                type="info"
                showIcon
                style={{ marginBottom: 16 }}
                title={`目标固件：v${firmware.version} · ${modelLabel(firmware.model)}`}
              />
            ) : null}
            <Space orientation="vertical" size={14} style={{ width: "100%" }}>
              <Radio.Group
                value={targetType}
                onChange={(event) => setTargetType(event.target.value)}
              >
                <Radio.Button value="all">全部该型号设备</Radio.Button>
                <Radio.Button value="devices">手动选择设备</Radio.Button>
              </Radio.Group>

              <Space wrap size={24}>
                <Space>
                  <span>仅在线设备</span>
                  <Switch checked={onlineOnly} onChange={setOnlineOnly} />
                </Space>
                <Space>
                  <span>跳过已是目标版本的设备</span>
                  <Switch checked={excludeCurrent} onChange={setExcludeCurrent} />
                </Space>
              </Space>

              {targetType === "devices" ? (
                <Table<Device>
                  rowKey="id"
                  size="small"
                  loading={devices.isLoading}
                  dataSource={eligibleDevices}
                  rowSelection={{
                    selectedRowKeys: selectedDevices,
                    onChange: (keys) => setSelectedDevices(keys.map(String)),
                  }}
                  pagination={{ pageSize: 8, showSizeChanger: false }}
                  locale={{ emptyText: "没有符合条件的设备" }}
                  columns={[
                    {
                      title: "设备",
                      key: "device",
                      render: (_, device) => (
                        <Space size={8}>
                          <StatusDot online={device.online} />
                          <span>{device.name}</span>
                          <span className="muted mono">{device.id}</span>
                        </Space>
                      ),
                    },
                    {
                      title: "固件",
                      dataIndex: "fw_version",
                      render: (value: string | null) => (value ? `v${value}` : "未知"),
                    },
                    {
                      title: "信号",
                      dataIndex: "rssi_dbm",
                      render: (value: number | null) => (value === null ? "—" : `${value} dBm`),
                    },
                  ]}
                />
              ) : (
                <Alert
                  type="warning"
                  showIcon
                  title={`将向该型号下 ${
                    excludeCurrent ? "版本低于目标版本的 " : ""
                  }${eligibleDevices.length} 台设备创建升级任务（含离线设备，上线后补发）`}
                />
              )}
            </Space>
          </div>
        ) : null}

        {step === 2 ? (
          <div>
            <Space orientation="vertical" size={6} style={{ width: "100%", marginBottom: 18 }}>
              <span>部署名称（可选）</span>
              <Input
                value={name}
                onChange={(event) => setName(event.target.value)}
                maxLength={128}
                placeholder="例如：基座 v1.1.0 灰度"
              />
            </Space>
            <Descriptions bordered column={1} size="small">
              <Descriptions.Item label="部署名称">
                {name.trim() || "自动生成"}
              </Descriptions.Item>
              <Descriptions.Item label="固件">
                {firmware ? `v${firmware.version} · ${modelLabel(firmware.model)}` : "—"}
              </Descriptions.Item>
              <Descriptions.Item label="目标">
                {targetType === "all"
                  ? `全部该型号设备（当前符合条件 ${eligibleDevices.length} 台）`
                  : `${selectedDevices.length} 台手选设备`}
              </Descriptions.Item>
              <Descriptions.Item label="选项">
                {onlineOnly ? "仅在线设备" : "包含离线设备"} ·{" "}
                {excludeCurrent ? "跳过已是目标版本的设备" : "不跳过当前版本"}
              </Descriptions.Item>
            </Descriptions>
            <div className="muted" style={{ marginTop: 14, fontSize: 13 }}>
              离线设备会保留「待下发」任务，重新上线后自动收到升级指令。
            </div>
          </div>
        ) : null}

        <Space style={{ marginTop: 28 }}>
          {step > 0 ? <Button onClick={() => setStep((value) => value - 1)}>上一步</Button> : null}
          {step < 2 ? (
            <Button type="primary" onClick={next}>
              下一步
            </Button>
          ) : (
            <Button
              type="primary"
              icon={<RocketOutlined />}
              loading={create.isPending}
              disabled={targetCount === 0}
              onClick={() => create.mutate()}
            >
              确认下发
            </Button>
          )}
        </Space>
      </Card>
    </>
  );
}

export default function NewDeploymentPage() {
  return (
    <Suspense fallback={<Skeleton active paragraph={{ rows: 10 }} />}>
      <NewDeploymentWizard />
    </Suspense>
  );
}
