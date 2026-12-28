import dayjs from "dayjs";

export function formatDateTime(value: string | null | undefined) {
  if (!value) return "—";
  return dayjs(value).format("YYYY-MM-DD HH:mm:ss");
}

export function formatRelative(value: string | null | undefined) {
  if (!value) return "从未";
  const seconds = Math.max(0, dayjs().diff(dayjs(value), "second"));
  if (seconds < 10) return "刚刚";
  if (seconds < 60) return `${seconds} 秒前`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes} 分钟前`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} 小时前`;
  return `${Math.floor(hours / 24)} 天前`;
}

export function formatBytes(bytes: number | null | undefined) {
  if (bytes === null || bytes === undefined) return "—";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / 1024 / 1024).toFixed(2)} MB`;
}

export function formatUptime(seconds: number | null | undefined) {
  if (seconds === null || seconds === undefined) return "—";
  const days = Math.floor(seconds / 86400);
  const hours = Math.floor((seconds % 86400) / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  if (days > 0) return `${days} 天 ${hours} 小时`;
  if (hours > 0) return `${hours} 小时 ${minutes} 分`;
  return `${minutes} 分钟`;
}

export function signalLabel(rssi: number | null | undefined) {
  if (rssi === null || rssi === undefined) return "—";
  if (rssi >= -60) return "强";
  if (rssi >= -70) return "良";
  if (rssi >= -80) return "弱";
  return "差";
}

export function modelLabel(model: string | null | undefined) {
  if (model === "desk-dock-s3") return "桌面基座 S3";
  if (model === "bottle-base-c3") return "检测底座 C3";
  if (model === "smart-bottle-s3") return "带摄像头一体板（旧款）";
  if (model === "bottle-v2") return "不带摄像头主控板（新款）";
  if (model === "camera-v1") return "独立摄像头板";
  return "未知型号";
}

/** App 默认水质阈值：≤300 ppm 好，301–500 中，>500 差。 */
export function waterGrade(tds: number | null | undefined) {
  if (tds === null || tds === undefined) {
    return { label: "—", color: "default" as const };
  }
  if (tds <= 300) return { label: "好", color: "success" as const };
  if (tds <= 500) return { label: "中", color: "warning" as const };
  return { label: "差", color: "error" as const };
}

export function batteryColor(pct: number | null | undefined) {
  if (pct === null || pct === undefined) return "default" as const;
  if (pct >= 50) return "success" as const;
  if (pct >= 20) return "warning" as const;
  return "error" as const;
}

const STATUS_TEXT: Record<string, string> = {
  pending: "待下发",
  sent: "已下发",
  downloading: "下载中",
  verifying: "校验中",
  applying: "写入中",
  success: "成功",
  partial: "部分成功",
  failed: "失败",
  cancelled: "已取消",
  running: "进行中",
};

export function statusText(status: string | null | undefined) {
  if (!status) return "—";
  return STATUS_TEXT[status] ?? status;
}

export function statusColor(status: string | null | undefined) {
  switch (status) {
    case "success":
      return "success";
    case "running":
    case "sent":
    case "downloading":
    case "verifying":
    case "applying":
      return "processing";
    case "failed":
      return "error";
    case "partial":
      return "warning";
    case "cancelled":
      return "default";
    default:
      return "default";
  }
}

const DEVICE_PROVISIONING_TEXT: Record<string, string> = {
  pending: "待烧录/待激活",
  active: "已激活",
  bound: "已绑定",
  disabled: "已停用",
  retired: "已报废",
};

export function deviceProvisioningText(status: string | null | undefined) {
  if (!status) return "—";
  return DEVICE_PROVISIONING_TEXT[status] ?? status;
}

export function deviceProvisioningColor(status: string | null | undefined) {
  switch (status) {
    case "active":
      return "green";
    case "bound":
      return "blue";
    case "pending":
      return "gold";
    case "disabled":
      return "red";
    default:
      return "default";
  }
}

const PROVISIONING_TASK_TEXT: Record<string, string> = {
  pending: "待烧录",
  fetched: "工位已拉取",
  success: "烧录成功",
  failed: "烧录失败",
};

export function provisioningTaskText(status: string | null | undefined) {
  if (!status) return "—";
  return PROVISIONING_TASK_TEXT[status] ?? status;
}

const STATION_STATUS_TEXT: Record<string, string> = {
  pending: "待确认",
  active: "已配对",
  revoked: "已吊销",
  denied: "已拒绝",
  expired: "已过期",
};

export function stationStatusText(status: string | null | undefined) {
  if (!status) return "—";
  return STATION_STATUS_TEXT[status] ?? status;
}

export function stationStatusColor(status: string | null | undefined) {
  switch (status) {
    case "active":
      return "success";
    case "pending":
      return "gold";
    case "revoked":
    case "denied":
      return "red";
    default:
      return "default";
  }
}

export function provisioningTaskColor(status: string | null | undefined) {
  switch (status) {
    case "success":
      return "success";
    case "fetched":
      return "processing";
    case "failed":
      return "error";
    case "pending":
      return "gold";
    default:
      return "default";
  }
}

export function deviceStatusText(device: {
  online: boolean;
  offline_reason: string | null;
}) {
  if (device.online) return "在线";
  if (device.offline_reason === "never") return "从未上线";
  if (device.offline_reason === "stale") return "心跳超时";
  if (device.offline_reason === "backend_start") return "服务重启";
  return "离线";
}

const EVENT_LABELS: Record<string, string> = {
  registered: "首次注册",
  provisioned: "烧录完成",
  activated: "设备激活",
  revoked: "设备吊销",
  claim_code_sent: "发送认领码",
  bound: "绑定账号",
  unbound: "解绑账号",
  online: "上线",
  offline: "离线",
  fw_changed: "固件变化",
  ota_command_sent: "下发升级",
  ota_success: "升级成功",
  ota_failed: "升级失败",
  ota_cancelled: "升级取消",
  ota_skipped_current: "已是目标版本",
};

export function eventTypeLabel(type: string) {
  return EVENT_LABELS[type] ?? type;
}

export function eventTypeColor(type: string) {
  switch (type) {
    case "online":
    case "ota_success":
    case "activated":
    case "bound":
      return "success";
    case "offline":
    case "registered":
    case "unbound":
      return "default";
    case "fw_changed":
    case "provisioned":
      return "purple";
    case "ota_command_sent":
    case "claim_code_sent":
      return "blue";
    case "ota_failed":
    case "revoked":
      return "error";
    case "ota_cancelled":
      return "warning";
    default:
      return "default";
  }
}
