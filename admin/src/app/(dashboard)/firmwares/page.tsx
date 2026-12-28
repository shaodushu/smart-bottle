"use client";

import {
  CloudUploadOutlined,
  DeleteOutlined,
  DownloadOutlined,
  InboxOutlined,
  ReloadOutlined,
} from "@ant-design/icons";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Alert,
  App,
  Button,
  Form,
  Input,
  Modal,
  Popconfirm,
  Progress,
  Select,
  Space,
  Table,
  Tag,
  Typography,
  Upload,
} from "antd";
import type { ColumnsType } from "antd/es/table";
import { useState } from "react";

import { PageHeader } from "@/components/PageHeader";
import { apiDelete, apiGet, uploadFirmware } from "@/lib/api";
import { formatBytes, formatDateTime, modelLabel } from "@/lib/format";
import type { Firmware, Page } from "@/lib/types";

const MODELS = [
  { value: "smart-bottle-s3", label: "喝一杯水" },
  { value: "bottle-v2", label: "喝一杯水 v2（新款主控）" },
  { value: "camera-v1", label: "独立摄像头" },
  { value: "desk-dock-s3", label: "桌面基座 S3" },
  { value: "bottle-base-c3", label: "检测底座 C3" },
];

export default function FirmwaresPage() {
  const { message } = App.useApp();
  const queryClient = useQueryClient();
  const [open, setOpen] = useState(false);
  const [file, setFile] = useState<File | null>(null);
  const [progress, setProgress] = useState(0);
  const [uploading, setUploading] = useState(false);
  const [modelFilter, setModelFilter] = useState<string | undefined>();
  const [form] = Form.useForm<{ model: string; version: string; notes?: string }>();

  const firmwareParams = new URLSearchParams({ page_size: "100" });
  if (modelFilter) firmwareParams.set("model", modelFilter);

  const firmwares = useQuery({
    queryKey: ["firmwares", modelFilter],
    queryFn: () =>
      apiGet<Page<Firmware>>(`/api/v1/admin/firmwares?${firmwareParams.toString()}`),
  });

  const remove = useMutation({
    mutationFn: (id: string) => apiDelete(`/api/v1/admin/firmwares/${id}`),
    onSuccess: () => {
      message.success("固件已删除");
      queryClient.invalidateQueries({ queryKey: ["firmwares"] });
    },
    onError: (error: Error) => message.error(error.message),
  });

  const submit = async () => {
    const values = await form.validateFields();
    if (!file) {
      message.error("请选择 .bin 固件文件");
      return;
    }
    setUploading(true);
    setProgress(0);
    try {
      await uploadFirmware(file, values, setProgress);
      message.success(`固件 v${values.version} 上传成功`);
      setOpen(false);
      setFile(null);
      form.resetFields();
      queryClient.invalidateQueries({ queryKey: ["firmwares"] });
    } catch (error) {
      message.error(error instanceof Error ? error.message : "上传失败");
    } finally {
      setUploading(false);
    }
  };

  const columns: ColumnsType<Firmware> = [
    {
      title: "版本",
      dataIndex: "version",
      width: 110,
      render: (value: string) => <Tag color="blue">v{value}</Tag>,
    },
    {
      title: "型号",
      dataIndex: "model",
      width: 140,
      render: (value: string) => modelLabel(value),
    },
    {
      title: "大小",
      dataIndex: "size_bytes",
      width: 100,
      render: (value: number) => formatBytes(value),
    },
    {
      title: "SHA-256",
      dataIndex: "sha256",
      width: 180,
      render: (value: string) => (
        <Typography.Text className="mono" copyable={{ text: value }}>
          {value.slice(0, 12)}…
        </Typography.Text>
      ),
    },
    {
      title: "上传人",
      dataIndex: "uploaded_by",
      width: 100,
      render: (value: string | null) => value || "—",
    },
    {
      title: "上传时间",
      dataIndex: "created_at",
      width: 180,
      render: (value: string) => formatDateTime(value),
    },
    {
      title: "被引用",
      dataIndex: "deployment_count",
      width: 90,
      render: (value: number) => (value > 0 ? `${value} 次` : "—"),
    },
    {
      title: "操作",
      key: "actions",
      width: 170,
      render: (_, firmware) => (
        <Space size={2}>
          <Button
            type="link"
            size="small"
            icon={<DownloadOutlined />}
            href={`/api/v1/admin/firmwares/${firmware.id}/download`}
          >
            下载
          </Button>
          <Popconfirm
            title="删除固件"
            description={
              firmware.deployment_count > 0
                ? "该固件已被升级任务引用，无法删除"
                : "删除后不影响已上传文件的历史审计，但列表不再显示。"
            }
            okText="删除"
            cancelText="取消"
            onConfirm={() => remove.mutate(firmware.id)}
            disabled={firmware.deployment_count > 0}
          >
            <Button
              type="link"
              size="small"
              danger
              icon={<DeleteOutlined />}
              disabled={firmware.deployment_count > 0}
            >
              删除
            </Button>
          </Popconfirm>
        </Space>
      ),
    },
  ];

  return (
    <>
      <PageHeader
        title="固件"
        subtitle="上传 .bin 固件，供设备远程 OTA 下载与升级"
        extra={
          <Space>
            <Button icon={<ReloadOutlined />} onClick={() => firmwares.refetch()}>
              刷新
            </Button>
            <Button type="primary" icon={<CloudUploadOutlined />} onClick={() => setOpen(true)}>
              上传固件
            </Button>
          </Space>
        }
      />

      <Space wrap style={{ marginBottom: 16 }}>
        <Select
          allowClear
          value={modelFilter}
          placeholder="全部型号"
          style={{ width: 210 }}
          onChange={(value) => setModelFilter(value)}
          options={MODELS}
        />
        <span className="muted" style={{ fontSize: 13 }}>
          上传固件时请选择与设备型号一致的固件，OTA 只会下发到同型号设备
        </span>
      </Space>

      {firmwares.error ? (
        <Alert
          type="error"
          showIcon
          title="固件列表加载失败"
          description={firmwares.error instanceof Error ? firmwares.error.message : "请稍后重试"}
          action={<Button onClick={() => firmwares.refetch()}>重试</Button>}
          style={{ marginBottom: 16 }}
        />
      ) : null}

      <Table<Firmware>
        rowKey="id"
        columns={columns}
        dataSource={firmwares.data?.items ?? []}
        loading={firmwares.isLoading}
        scroll={{ x: 1080 }}
        pagination={false}
        locale={{ emptyText: "还没有固件，先上传一个 .bin 文件" }}
      />

      <Modal
        title="上传固件"
        open={open}
        onCancel={() => {
          if (!uploading) setOpen(false);
        }}
        onOk={submit}
        okText="上传"
        cancelText="取消"
        confirmLoading={uploading}
        destroyOnHidden
      >
        <Form form={form} layout="vertical" initialValues={{ model: "desk-dock-s3" }}>
          <Form.Item
            name="model"
            label="设备型号"
            rules={[{ required: true, message: "请选择设备型号" }]}
          >
            <Select options={MODELS} />
          </Form.Item>
          <Form.Item
            name="version"
            label="固件版本"
            rules={[
              { required: true, message: "请输入版本号" },
              {
                pattern: /^v?\d+\.\d+\.\d+$/,
                message: "版本号需为 X.Y.Z 格式",
              },
            ]}
          >
            <Input placeholder="例如 1.1.0" />
          </Form.Item>
          <Form.Item name="notes" label="更新说明">
            <Input.TextArea rows={3} maxLength={500} showCount />
          </Form.Item>
          <Form.Item label="固件文件" required>
            <Upload.Dragger
              accept=".bin"
              maxCount={1}
              beforeUpload={(selected) => {
                if (!selected.name.toLowerCase().endsWith(".bin")) {
                  message.error("只接受 .bin 固件文件");
                  return Upload.LIST_IGNORE;
                }
                if (selected.size > 16 * 1024 * 1024) {
                  message.error("固件不能超过 16 MB");
                  return Upload.LIST_IGNORE;
                }
                setFile(selected as File);
                return false;
              }}
              onRemove={() => setFile(null)}
              fileList={
                file
                  ? [
                      {
                        uid: "selected",
                        name: file.name,
                        status: "done",
                        size: file.size,
                      },
                    ]
                  : []
              }
            >
              <p className="ant-upload-drag-icon">
                <InboxOutlined />
              </p>
              <p className="ant-upload-text">点击或拖拽 .bin 固件到这里</p>
              <p className="ant-upload-hint">后端会校验 ESP 镜像 magic 与 SHA-256，最大 16 MB</p>
            </Upload.Dragger>
          </Form.Item>
          {uploading ? <Progress percent={progress} /> : null}
        </Form>
      </Modal>
    </>
  );
}
