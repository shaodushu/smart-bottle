"use client";

import { CodeOutlined, CopyOutlined } from "@ant-design/icons";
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
        subtitle="ESP32 通过 MQTT 上报状态与心跳，并通过签名 URL 下载固件"
      />

      <Alert
        type="warning"
        showIcon
        title="MQTT 密码只保存在服务器环境变量与设备 NVS 中"
        description="本页不展示密码。设备端使用 MQTT_DEVICE_USERNAME / MQTT_DEVICE_PASSWORD 连接，client_id 必须等于设备 ID。"
        style={{ marginBottom: 16 }}
      />

      <Card variant="borderless" title="MQTT 接入信息">
        <Descriptions column={2} size="small" bordered>
          <Descriptions.Item label="Host">{info.mqtt_host}</Descriptions.Item>
          <Descriptions.Item label="Port">{info.mqtt_port}</Descriptions.Item>
          <Descriptions.Item label="用户名">{info.mqtt_username}</Descriptions.Item>
          <Descriptions.Item label="Topic 前缀">
            <span className="mono">{info.topic_prefix}</span>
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

      <Card
        variant="borderless"
        title={
          <Space>
            <CodeOutlined /> 设备模拟器
          </Space>
        }
        style={{ marginTop: 16 }}
        extra={
          <Typography.Text
            className="mono"
            copyable={{ text: info.simulator_command, icon: <CopyOutlined /> }}
          >
            复制命令
          </Typography.Text>
        }
      >
        <Typography.Paragraph className="mono" copyable={{ text: info.simulator_command }}>
          {info.simulator_command}
        </Typography.Paragraph>
        <Typography.Paragraph type="secondary">
          先在 tools/device_sim 下执行 <span className="mono">uv sync</span>，并设置{" "}
          <span className="mono">MQTT_DEVICE_PASSWORD</span>。模拟器会连接 MQTT、上报心跳并执行
          OTA 下载与回报。
        </Typography.Paragraph>
        <Typography.Paragraph className="mono" copyable={{ text: `uv run sb-sim run --device-id <device_id> --model desk-dock-s3 --firmware 1.0.0 --mqtt-host ${info.mqtt_host} --mqtt-port 8080 --mqtt-transport websockets --mqtt-ws-path ${info.mqtt_ws_path} --mqtt-username device --heartbeat-interval 5` }}>
          WebSocket：uv run sb-sim run ... --mqtt-host {info.mqtt_host} --mqtt-port 8080
          --mqtt-transport websockets --mqtt-ws-path {info.mqtt_ws_path}
        </Typography.Paragraph>
      </Card>

      <Card variant="borderless" title="设备侧流程" style={{ marginTop: 16 }}>
        <ol style={{ margin: 0, paddingLeft: 20, lineHeight: 2 }}>
          <li>连接 MQTT（client_id = device_id），配置 retained LWT 为离线。</li>
          <li>先订阅 `ota/command`，再发布 retained online、hello 与 ota/check。</li>
          <li>每 30 秒发布 heartbeat，携带固件版本、RSSI、uptime 等。</li>
          <li>
            收到 ota 指令后下载签名 URL，边下边算 SHA-256；失败回报 failed，不切换分区。
          </li>
          <li>校验通过写入 OTA 分区并重启；新固件连上 MQTT 后回报 success。</li>
        </ol>
        <Space style={{ marginTop: 12 }}>
          <Tag color="blue">QoS 1</Tag>
          <Tag>指令不 retain</Tag>
          <Tag>离线任务由后台补发</Tag>
        </Space>
      </Card>
    </>
  );
}
