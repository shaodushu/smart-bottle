"use client";

import { useQuery } from "@tanstack/react-query";
import { Alert, Card, Descriptions, Skeleton, Space, Table, Tag, Typography } from "antd";

import { PageHeader } from "@/components/PageHeader";
import { apiGet } from "@/lib/api";
import type { OnboardingInfo } from "@/lib/types";

export default function OnboardingPage() {
  const onboarding = useQuery({
    queryKey: ["onboarding"],
    queryFn: () => apiGet<OnboardingInfo>("/api/v1/admin/device-onboarding"),
  });

  if (onboarding.isLoading) {
    return (
      <>
        <PageHeader title="设备接入" />
        <Skeleton active paragraph={{ rows: 8 }} />
      </>
    );
  }

  if (onboarding.error || !onboarding.data) {
    return (
      <>
        <PageHeader title="设备接入" />
        <Alert
          type="error"
          showIcon
          title="接入信息加载失败"
          description={onboarding.error instanceof Error ? onboarding.error.message : "请稍后重试"}
        />
      </>
    );
  }

  const info = onboarding.data;
  const topics = Object.entries(info.topics).map(([key, topic]) => ({ key, topic }));

  return (
    <>
      <PageHeader
        title="设备接入"
        subtitle="产线写入一机一密 → 用户 BLE 配网 → 设备激活 → 邮件认领码绑定"
      />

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
          dataSource={topics}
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
            产线：<span className="mono">tools/provision/create_task.py</span> 创建任务，后台生成
            一机一密并创建 dynsec 客户端。
          </li>
          <li>
            烧录：<span className="mono">tools/provision/flash_device.py</span> 写入 NVS（device_id、
            MQTT 凭证、api_base、激活 token）。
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
  );
}
