"use client";

import {
  ArrowLeftOutlined,
  ReloadOutlined,
  RedoOutlined,
  StopOutlined,
} from "@ant-design/icons";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Alert,
  App,
  Button,
  Card,
  Descriptions,
  Popconfirm,
  Progress,
  Space,
  Statistic,
  Table,
  Tag,
  Tooltip,
} from "antd";
import type { ColumnsType } from "antd/es/table";
import Link from "next/link";
import { useParams } from "next/navigation";

import { PageHeader } from "@/components/PageHeader";
import { apiGet, apiPost } from "@/lib/api";
import {
  formatDateTime,
  formatRelative,
  modelLabel,
  statusColor,
  statusText,
} from "@/lib/format";
import type { DeploymentDetail, Task } from "@/lib/types";

export default function DeploymentDetailPage() {
  const params = useParams<{ id: string }>();
  const deploymentId = String(params.id);
  const queryClient = useQueryClient();
  const { message } = App.useApp();

  const deployment = useQuery({
    queryKey: ["deployment", deploymentId],
    queryFn: () =>
      apiGet<DeploymentDetail>(`/api/v1/admin/deployments/${encodeURIComponent(deploymentId)}`),
    refetchInterval: (query) => {
      const status = query.state.data?.status;
      return status === "success" || status === "failed" || status === "cancelled" ? 15000 : 3000;
    },
  });

  const invalidate = () => {
    queryClient.invalidateQueries({ queryKey: ["deployment", deploymentId] });
    queryClient.invalidateQueries({ queryKey: ["deployments"] });
    queryClient.invalidateQueries({ queryKey: ["stats"] });
  };

  const retryAll = useMutation({
    mutationFn: () =>
      apiPost(`/api/v1/admin/deployments/${deploymentId}/retry`, {}),
    onSuccess: () => {
      message.success("已提交重试");
      invalidate();
    },
    onError: (error: Error) => message.error(error.message),
  });

  const retryTask = useMutation({
    mutationFn: (taskId: string) =>
      apiPost(`/api/v1/admin/deployments/${deploymentId}/tasks/${taskId}/retry`, {}),
    onSuccess: () => {
      message.success("已提交重试");
      invalidate();
    },
    onError: (error: Error) => message.error(error.message),
  });

  const cancel = useMutation({
    mutationFn: () => apiPost(`/api/v1/admin/deployments/${deploymentId}/cancel`, {}),
    onSuccess: () => {
      message.success("已取消未终态任务");
      invalidate();
    },
    onError: (error: Error) => message.error(error.message),
  });

  if (deployment.isLoading) {
    return (
      <>
        <PageHeader title="升级详情" />
        <Card variant="borderless" loading />
      </>
    );
  }

  if (deployment.error || !deployment.data) {
    return (
      <>
        <PageHeader title="升级详情" />
        <Alert
          type="error"
          showIcon
          title="部署加载失败"
          description={deployment.error instanceof Error ? deployment.error.message : "部署不存在"}
          action={<Button onClick={() => deployment.refetch()}>重试</Button>}
        />
      </>
    );
  }

  const data = deployment.data;
  const terminal = ["success", "partial", "failed", "cancelled"].includes(data.status);
  const canRetry = data.failed_count + data.cancelled_count > 0;
  const canCancel = !terminal && data.cancel_requested_at === null;

  const columns: ColumnsType<Task> = [
    {
      title: "设备",
      key: "device",
      width: 200,
      render: (_, task) =>
        task.device ? (
          <div>
            <Link href={`/devices/${task.device.id}`} style={{ fontWeight: 600 }}>
              {task.device.name}
            </Link>
            <div className="muted mono" style={{ fontSize: 12 }}>
              {task.device.id}
            </div>
          </div>
        ) : (
          <span className="muted">—</span>
        ),
    },
    {
      title: "尝试",
      dataIndex: "attempt",
      width: 70,
      render: (value: number) => `#${value}`,
    },
    {
      title: "版本",
      key: "version",
      width: 120,
      render: (_, task) =>
        task.from_version ? `${task.from_version} → ${task.to_version}` : task.to_version,
    },
    {
      title: "状态",
      dataIndex: "status",
      width: 110,
      render: (value: string) => <Tag color={statusColor(value)}>{statusText(value)}</Tag>,
    },
    {
      title: "进度",
      key: "progress",
      width: 150,
      render: (_, task) => (
        <Progress
          percent={task.progress}
          size="small"
          status={task.status === "failed" ? "exception" : undefined}
        />
      ),
    },
    {
      title: "更新时间",
      dataIndex: "last_report_at",
      width: 140,
      render: (value: string | null, task) => (
        <Tooltip title={formatDateTime(value || task.created_at)}>
          {formatRelative(value || task.created_at)}
        </Tooltip>
      ),
    },
    {
      title: "错误",
      key: "error",
      width: 190,
      render: (_, task) =>
        task.error_message ? (
          <Tooltip title={task.error_message}>
            <span className="muted">{task.error_code || "失败"}</span>
          </Tooltip>
        ) : (
          <span className="muted">—</span>
        ),
    },
    {
      title: "操作",
      key: "actions",
      width: 90,
      render: (_, task) =>
        ["failed", "cancelled"].includes(task.status) ? (
          <Button
            type="link"
            size="small"
            icon={<RedoOutlined />}
            loading={retryTask.isPending}
            onClick={() => retryTask.mutate(task.id)}
          >
            重试
          </Button>
        ) : null,
    },
  ];

  return (
    <>
      <PageHeader
        title={
          <Space size={10}>
            {data.name}
            <Tag color={statusColor(data.status)}>{statusText(data.status)}</Tag>
          </Space>
        }
        subtitle={
          <Space wrap size={12}>
            <span className="mono">{data.id}</span>
            <span>v{data.firmware.version}</span>
            <span>{modelLabel(data.firmware.model)}</span>
            <span>创建于 {formatDateTime(data.created_at)}</span>
          </Space>
        }
        extra={
          <Space>
            <Link href="/deployments">
              <Button icon={<ArrowLeftOutlined />}>返回</Button>
            </Link>
            <Button icon={<ReloadOutlined />} onClick={() => deployment.refetch()}>
              刷新
            </Button>
            {canRetry ? (
              <Button
                icon={<RedoOutlined />}
                loading={retryAll.isPending}
                onClick={() => retryAll.mutate()}
              >
                重试失败任务
              </Button>
            ) : null}
            {canCancel ? (
              <Popconfirm
                title="取消升级"
                description="正在写入固件的设备无法取消，其余未终态任务会标记为已取消。"
                okText="取消升级"
                cancelText="返回"
                onConfirm={() => cancel.mutate()}
              >
                <Button danger icon={<StopOutlined />} loading={cancel.isPending}>
                  取消升级
                </Button>
              </Popconfirm>
            ) : null}
          </Space>
        }
      />

      <Card variant="borderless">
        <Space size={40} wrap style={{ marginBottom: 18 }}>
          <Statistic title="目标设备" value={data.total_count} />
          <Statistic title="成功" value={data.success_count} valueStyle={{ color: "#12B76A" }} />
          <Statistic title="失败" value={data.failed_count} valueStyle={{ color: "#F04438" }} />
          <Statistic title="待下发" value={data.pending_count} />
          <Statistic title="进行中" value={data.in_progress_count} />
        </Space>
        <Progress
          percent={data.progress_percent}
          status={data.failed_count > 0 ? "exception" : undefined}
          strokeColor="#12B76A"
        />
        <Descriptions column={3} size="small" style={{ marginTop: 18 }}>
          <Descriptions.Item label="目标">
            {data.target.type === "all"
              ? "全部该型号设备"
              : `手选 ${data.target.device_ids?.length ?? 0} 台`}
          </Descriptions.Item>
          <Descriptions.Item label="仅在线">{data.target.online_only ? "是" : "否"}</Descriptions.Item>
          <Descriptions.Item label="跳过当前版本">
            {data.target.exclude_current_version ? "是" : "否"}
          </Descriptions.Item>
          <Descriptions.Item label="开始时间">{formatDateTime(data.started_at)}</Descriptions.Item>
          <Descriptions.Item label="完成时间">{formatDateTime(data.completed_at)}</Descriptions.Item>
          <Descriptions.Item label="取消请求">
            {formatDateTime(data.cancel_requested_at)}
          </Descriptions.Item>
        </Descriptions>
      </Card>

      <Card variant="borderless" title="设备任务" style={{ marginTop: 16 }}>
        <Table<Task>
          rowKey="id"
          columns={columns}
          dataSource={data.tasks}
          pagination={false}
          scroll={{ x: 1100 }}
          locale={{ emptyText: "没有任务" }}
        />
        <div className="muted" style={{ fontSize: 12, marginTop: 12 }}>
          列表展示最近 50 个任务；状态每 3 秒自动刷新，终态后降为 15 秒。
        </div>
      </Card>
    </>
  );
}
