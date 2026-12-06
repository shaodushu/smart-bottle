"use client";

import {
  CheckCircleOutlined,
  CloudServerOutlined,
  DesktopOutlined,
  ExclamationCircleOutlined,
  RocketOutlined,
} from "@ant-design/icons";
import { useQuery } from "@tanstack/react-query";
import {
  Alert,
  Badge,
  Button,
  Card,
  Col,
  Empty,
  Progress,
  Row,
  Skeleton,
  Space,
  Tag,
} from "antd";
import Link from "next/link";

import { PageHeader } from "@/components/PageHeader";
import { StatCard } from "@/components/StatCard";
import { apiGet } from "@/lib/api";
import {
  eventTypeColor,
  eventTypeLabel,
  formatRelative,
  modelLabel,
  statusColor,
  statusText,
} from "@/lib/format";
import type { Deployment, Page, Stats } from "@/lib/types";

export default function DashboardPage() {
  const stats = useQuery({
    queryKey: ["stats"],
    queryFn: () => apiGet<Stats>("/api/v1/admin/stats"),
    refetchInterval: 5000,
  });
  const deployments = useQuery({
    queryKey: ["dashboard-deployments"],
    queryFn: () => apiGet<Page<Deployment>>("/api/v1/admin/deployments?page_size=6"),
    refetchInterval: 5000,
  });

  if (stats.isLoading) {
    return (
      <>
        <PageHeader title="总览" subtitle="设备在线状态、固件分布与升级进度" />
        <Skeleton active paragraph={{ rows: 10 }} />
      </>
    );
  }

  if (stats.error || !stats.data) {
    return (
      <>
        <PageHeader title="总览" />
        <Alert
          type="error"
          showIcon
          title="总览加载失败"
          description={stats.error instanceof Error ? stats.error.message : "请稍后重试"}
          action={<Button onClick={() => stats.refetch()}>重试</Button>}
        />
      </>
    );
  }

  const data = stats.data;
  const onlineRate =
    data.devices.total > 0 ? Math.round((data.devices.online / data.devices.total) * 100) : 0;
  const versionTotal = data.devices.firmware_versions.reduce((sum, item) => sum + item.count, 0);

  return (
    <>
      <PageHeader
        title="总览"
        subtitle={`服务器 ${data.system.version} · 已运行 ${Math.floor(data.system.uptime_s / 60)} 分钟`}
        extra={
          <Space size={10}>
            <Badge
              status={data.system.mqtt_connected ? "success" : "error"}
              text={data.system.mqtt_connected ? "MQTT 已连接" : "MQTT 未连接"}
            />
            <Badge status={data.system.db_ok ? "success" : "error"} text="数据库正常" />
          </Space>
        }
      />

      <div className="stat-grid">
        <StatCard
          label={
            <>
              <DesktopOutlined /> 在线设备
            </>
          }
          value={`${data.devices.online} / ${data.devices.total}`}
          foot={`在线率 ${onlineRate}% · 离线 ${data.devices.offline} 台`}
          accent="#2F6BFF"
        />
        <StatCard
          label={
            <>
              <RocketOutlined /> 升级进行中
            </>
          }
          value={data.deployments.running}
          foot={`待下发任务 ${data.tasks.pending} 个`}
          accent="#FF7A45"
        />
        <StatCard
          label={
            <>
              <CheckCircleOutlined /> 24h 升级成功
            </>
          }
          value={data.tasks.success_24h}
          foot={`部署成功 ${data.deployments.success_24h} 个`}
          accent="#12B76A"
        />
        <StatCard
          label={
            <>
              <ExclamationCircleOutlined /> 24h 升级失败
            </>
          }
          value={data.tasks.failed_24h}
          foot={`部署失败 ${data.deployments.failed_24h} 个`}
          accent="#F04438"
        />
      </div>

      <Row gutter={[16, 16]} style={{ marginTop: 16 }}>
        <Col xs={24} xl={10}>
          <Card
            variant="borderless"
            title="固件版本分布"
            extra={<Link href="/firmwares">管理固件</Link>}
            style={{ height: "100%" }}
          >
            {data.devices.firmware_versions.length === 0 ? (
              <Empty description="还没有设备心跳" image={Empty.PRESENTED_IMAGE_SIMPLE} />
            ) : (
              data.devices.firmware_versions.map((item) => (
                <div className="distribution-row" key={`${item.model}-${item.version}`}>
                  <div>
                    <div style={{ fontWeight: 600 }}>
                      {item.version ? `v${item.version}` : "未知版本"}
                    </div>
                    <div className="muted" style={{ fontSize: 12 }}>
                      {modelLabel(item.model)}
                    </div>
                  </div>
                  <Progress
                    percent={versionTotal ? Math.round((item.count / versionTotal) * 100) : 0}
                    showInfo={false}
                    strokeColor="#2F6BFF"
                  />
                  <div style={{ textAlign: "right", fontWeight: 700 }}>{item.count}</div>
                </div>
              ))
            )}
            {data.firmwares.latest.length > 0 ? (
              <div className="muted" style={{ fontSize: 12, marginTop: 14 }}>
                最新固件：
                {data.firmwares.latest
                  .map((item) => `${modelLabel(item.model)} v${item.version}`)
                  .join(" · ")}
              </div>
            ) : null}
          </Card>
        </Col>
        <Col xs={24} xl={14}>
          <Card
            variant="borderless"
            title="最近事件"
            extra={<Link href="/events">全部事件</Link>}
            style={{ height: "100%" }}
          >
            {data.recent_events.length === 0 ? (
              <Empty description="暂无设备事件" image={Empty.PRESENTED_IMAGE_SIMPLE} />
            ) : (
              <div>
                {data.recent_events.slice(0, 6).map((event) => (
                  <div
                    key={event.id}
                    style={{
                      display: "flex",
                      gap: 12,
                      padding: "10px 0",
                      borderBottom: "1px dashed var(--brand-line)",
                    }}
                  >
                    <Tag color={eventTypeColor(event.type)}>
                      {eventTypeLabel(event.type)}
                    </Tag>
                    <div style={{ flex: 1 }}>
                      <Space size={8}>
                        <Link href={`/devices/${event.device_id}`}>
                          {event.device_name || event.device_id}
                        </Link>
                        <span className="muted" style={{ fontSize: 12 }}>
                          {formatRelative(event.created_at)}
                        </span>
                      </Space>
                      <div className="muted" style={{ marginTop: 4, fontSize: 13 }}>
                        {event.message || "—"}
                      </div>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </Card>
        </Col>
      </Row>

      <Card
        variant="borderless"
        title="最近升级部署"
        extra={
          <Space>
            <Link href="/deployments">
              <Button>全部部署</Button>
            </Link>
            <Link href="/deployments/new">
              <Button type="primary" icon={<RocketOutlined />}>
                发起升级
              </Button>
            </Link>
          </Space>
        }
        style={{ marginTop: 16 }}
      >
        {deployments.data?.items.length ? (
          <div>
            {deployments.data.items.map((deployment) => (
              <div
                key={deployment.id}
                style={{
                  display: "flex",
                  gap: 12,
                  padding: "10px 0",
                  borderBottom: "1px dashed var(--brand-line)",
                }}
              >
                <CloudServerOutlined style={{ fontSize: 22, color: "#2F6BFF", marginTop: 4 }} />
                <div style={{ flex: 1 }}>
                  <Space size={8}>
                    <Link href={`/deployments/${deployment.id}`}>{deployment.name}</Link>
                    <Tag color={statusColor(deployment.status)}>
                      {statusText(deployment.status)}
                    </Tag>
                  </Space>
                  <Space wrap size={16} style={{ marginTop: 6 }}>
                    <span>
                      v{deployment.firmware.version} · {modelLabel(deployment.firmware.model)}
                    </span>
                    <span className="muted">
                      成功 {deployment.success_count}/{deployment.total_count} · 待下发{" "}
                      {deployment.pending_count}
                    </span>
                    <span className="muted">{formatRelative(deployment.created_at)}</span>
                  </Space>
                </div>
                <Link href={`/deployments/${deployment.id}`}>查看</Link>
              </div>
            ))}
          </div>
        ) : (
          <Empty description="还没有升级部署" image={Empty.PRESENTED_IMAGE_SIMPLE}>
            <Link href="/deployments/new">
              <Button type="primary">发起第一次升级</Button>
            </Link>
          </Empty>
        )}
      </Card>
    </>
  );
}
