"use client";

import { ReloadOutlined, TeamOutlined } from "@ant-design/icons";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Alert,
  App,
  Button,
  Card,
  Descriptions,
  Empty,
  Input,
  Modal,
  Popconfirm,
  Space,
  Table,
  Tag,
  Tooltip,
} from "antd";
import type { ColumnsType } from "antd/es/table";
import Link from "next/link";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { apiGet, apiPost } from "@/lib/api";
import { formatDateTime, formatRelative } from "@/lib/format";
import type { AppUser, AppUserDetail, Page } from "@/lib/types";

export default function UsersPage() {
  const queryClient = useQueryClient();
  const { message } = App.useApp();
  const [q, setQ] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(20);
  const [selectedId, setSelectedId] = useState<string | null>(null);

  const params = new URLSearchParams({ page: String(page), page_size: String(pageSize) });
  if (q.trim()) params.set("q", q.trim());

  const users = useQuery({
    queryKey: ["app-users", q, page, pageSize],
    queryFn: () => apiGet<Page<AppUser>>(`/api/v1/admin/users?${params.toString()}`),
    placeholderData: (previous) => previous,
  });

  const detail = useQuery({
    queryKey: ["app-user", selectedId],
    queryFn: () => apiGet<AppUserDetail>(`/api/v1/admin/users/${selectedId}`),
    enabled: selectedId !== null,
  });

  const action = useMutation({
    mutationFn: ({ path, label }: { path: string; label: string }) =>
      apiPost(path, {}).then(() => label),
    onSuccess: (label) => {
      message.success(`${label}成功`);
      queryClient.invalidateQueries({ queryKey: ["app-users"] });
      queryClient.invalidateQueries({ queryKey: ["app-user"] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const columns: ColumnsType<AppUser> = [
    {
      title: "账号",
      key: "account",
      render: (_, user) => (
        <div>
          <span style={{ fontWeight: 700 }}>{user.display_name || user.email}</span>
          <div className="muted mono" style={{ marginTop: 4 }}>
            {user.email}
          </div>
        </div>
      ),
    },
    {
      title: "状态",
      dataIndex: "is_active",
      width: 100,
      render: (value: boolean) =>
        value ? <Tag color="success">正常</Tag> : <Tag color="error">已禁用</Tag>,
    },
    {
      title: "绑定设备",
      key: "devices",
      width: 220,
      render: (_, user) =>
        user.devices.length === 0 ? (
          <span className="muted">未绑定</span>
        ) : (
          <Space size={4} wrap>
            {user.devices.map((device) => (
              <Tag key={device.id} color={device.online ? "success" : "default"}>
                {device.name}
              </Tag>
            ))}
          </Space>
        ),
    },
    {
      title: "设备数",
      dataIndex: "device_count",
      width: 90,
      render: (value: number) => `${value} 台`,
    },
    {
      title: "最后登录",
      dataIndex: "last_login_at",
      width: 140,
      render: (value: string | null) =>
        value ? (
          <Tooltip title={formatDateTime(value)}>{formatRelative(value)}</Tooltip>
        ) : (
          <span className="muted">从未</span>
        ),
    },
    {
      title: "注册时间",
      dataIndex: "created_at",
      width: 160,
      render: (value: string) => formatDateTime(value),
    },
    {
      title: "操作",
      key: "actions",
      width: 280,
      render: (_, user) => (
        <Space size={4} wrap>
          <Button size="small" type="link" onClick={() => setSelectedId(user.id)}>
            详情
          </Button>
          {user.is_active ? (
            <Popconfirm
              title="禁用该账号？"
              description="会立即撤销其所有登录会话与 MQTT 凭证，App 将无法再连接。"
              okText="禁用"
              cancelText="取消"
              onConfirm={() =>
                action.mutate({
                  path: `/api/v1/admin/users/${user.id}/disable`,
                  label: "禁用账号",
                })
              }
            >
              <Button size="small" type="link" danger>
                禁用
              </Button>
            </Popconfirm>
          ) : (
            <Button
              size="small"
              type="link"
              onClick={() =>
                action.mutate({
                  path: `/api/v1/admin/users/${user.id}/enable`,
                  label: "启用账号",
                })
              }
            >
              启用
            </Button>
          )}
          <Popconfirm
            title="撤销该账号的全部会话？"
            description="已登录的设备会立即掉线，需要重新登录。"
            okText="撤销"
            cancelText="取消"
            onConfirm={() =>
              action.mutate({
                path: `/api/v1/admin/users/${user.id}/sessions/revoke`,
                label: "撤销会话",
              })
            }
          >
            <Button size="small" type="link">
              撤销会话
            </Button>
          </Popconfirm>
        </Space>
      ),
    },
  ];

  return (
    <>
      <PageHeader
        title="用户"
        subtitle="App 账号、设备绑定与登录会话"
        extra={
          <Button icon={<ReloadOutlined />} onClick={() => users.refetch()}>
            刷新
          </Button>
        }
      />

      <Space wrap style={{ marginBottom: 16 }}>
        <Input.Search
          allowClear
          placeholder="搜索邮箱或昵称"
          style={{ width: 280 }}
          onSearch={(value) => {
            setQ(value);
            setPage(1);
          }}
        />
      </Space>

      {users.error ? (
        <Alert
          type="error"
          showIcon
          title="用户列表加载失败"
          description={users.error instanceof Error ? users.error.message : "请稍后重试"}
          action={<Button onClick={() => users.refetch()}>重试</Button>}
          style={{ marginBottom: 16 }}
        />
      ) : null}

      <Table<AppUser>
        rowKey="id"
        columns={columns}
        dataSource={users.data?.items ?? []}
        loading={users.isLoading}
        scroll={{ x: 1100 }}
        pagination={{
          current: page,
          pageSize,
          total: users.data?.total ?? 0,
          showSizeChanger: true,
          showTotal: (total) => `共 ${total} 个账号`,
          onChange: (nextPage, nextSize) => {
            setPage(nextPage);
            setPageSize(nextSize);
          },
        }}
        locale={{ emptyText: "还没有 App 账号" }}
      />

      <Modal
        title={
          <Space>
            <TeamOutlined />
            账号详情
          </Space>
        }
        open={selectedId !== null}
        onCancel={() => setSelectedId(null)}
        footer={null}
        width={720}
        destroyOnHidden
      >
        {detail.isLoading ? (
          <Empty description="加载中…" image={Empty.PRESENTED_IMAGE_SIMPLE} />
        ) : detail.error ? (
          <Alert
            type="error"
            showIcon
            title="账号详情加载失败"
            description={detail.error instanceof Error ? detail.error.message : "请稍后重试"}
          />
        ) : detail.data ? (
          <>
            <Descriptions column={1} size="small" colon={false}>
              <Descriptions.Item label="邮箱">{detail.data.email}</Descriptions.Item>
              <Descriptions.Item label="昵称">
                {detail.data.display_name || "—"}
              </Descriptions.Item>
              <Descriptions.Item label="状态">
                {detail.data.is_active ? (
                  <Tag color="success">正常</Tag>
                ) : (
                  <Tag color="error">已禁用</Tag>
                )}
              </Descriptions.Item>
              <Descriptions.Item label="有效会话">
                {detail.data.active_sessions} 个
              </Descriptions.Item>
              <Descriptions.Item label="最后登录">
                {formatDateTime(detail.data.last_login_at)}
              </Descriptions.Item>
              <Descriptions.Item label="注册时间">
                {formatDateTime(detail.data.created_at)}
              </Descriptions.Item>
            </Descriptions>

            <Card
              variant="borderless"
              size="small"
              title="绑定设备"
              style={{ marginTop: 16 }}
              styles={{ body: { padding: 0 } }}
            >
              {detail.data.bindings.length === 0 ? (
                <Empty
                  description="未绑定任何设备"
                  image={Empty.PRESENTED_IMAGE_SIMPLE}
                  style={{ padding: 24 }}
                />
              ) : (
                <Table
                  rowKey="device_id"
                  size="small"
                  pagination={false}
                  dataSource={detail.data.bindings}
                  columns={[
                    {
                      title: "设备",
                      dataIndex: "name",
                      render: (name: string, binding) => (
                        <Link href={`/devices/${binding.device_id}`}>{name}</Link>
                      ),
                    },
                    {
                      title: "状态",
                      dataIndex: "online",
                      width: 90,
                      render: (online: boolean) =>
                        online ? (
                          <Tag color="success">在线</Tag>
                        ) : (
                          <Tag>离线</Tag>
                        ),
                    },
                    {
                      title: "绑定时间",
                      dataIndex: "bound_at",
                      width: 160,
                      render: (value: string) => formatDateTime(value),
                    },
                    {
                      title: "操作",
                      key: "actions",
                      width: 90,
                      render: (_, binding) => (
                        <Popconfirm
                          title="解绑该设备？"
                          description="解绑后设备回到可认领状态；新设备需用户重新申请邮件认领码，旧设备绑定码会轮换。"
                          okText="解绑"
                          cancelText="取消"
                          onConfirm={() =>
                            action.mutate({
                              path: `/api/v1/admin/users/${detail.data?.id}/devices/${encodeURIComponent(binding.device_id)}/unbind`,
                              label: "解绑设备",
                            })
                          }
                        >
                          <Button size="small" type="link" danger>
                            解绑
                          </Button>
                        </Popconfirm>
                      ),
                    },
                  ]}
                />
              )}
            </Card>
          </>
        ) : null}
      </Modal>
    </>
  );
}
