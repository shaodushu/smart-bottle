export interface Page<T> {
  items: T[];
  total: number;
  page: number;
  page_size: number;
}

export interface User {
  id: number;
  username: string;
  email?: string;
  display_name: string;
}

export interface AuthResponse {
  user: User;
  csrf_token: string;
  expires_at: string;
}

export interface ActiveTask {
  id: string;
  deployment_id: string;
  deployment_name: string;
  status: string;
  progress: number;
  attempt: number;
  to_version: string;
}

export interface Device {
  id: string;
  name: string;
  model: string;
  hardware_model: string | null;
  fw_version: string | null;
  online: boolean;
  offline_reason: string | null;
  last_seen_at: string | null;
  last_heartbeat_at: string | null;
  last_online_at: string | null;
  rssi_dbm: number | null;
  uptime_s: number | null;
  free_heap_bytes: number | null;
  ip_address: string | null;
  ssid: string | null;
  weight_g: number | null;
  calibration_error_g: number | null;
  water_temp_c: number | null;
  tds_ppm: number | null;
  turbidity_ntu: number | null;
  battery_pct: number | null;
  distance_cm: number | null;
  chip: string | null;
  mac: string | null;
  notes: string | null;
  /** 主设备关联的摄像头设备 ID；摄像头自身该字段为 null。 */
  camera_device_id: string | null;
  /** 只读：仅 camera-v1 设备返回当前占用它的主设备 ID，未关联为 null。 */
  linked_main_device_id: string | null;
  status: string;
  provisioned_at: string | null;
  activated_at: string | null;
  claim_required: boolean;
  first_seen_at: string;
  created_at: string;
  updated_at: string;
  last_seen_seconds_ago: number | null;
  active_task: ActiveTask | null;
}

export interface Heartbeat {
  id: number;
  received_at: string;
  device_ts: string | null;
  fw_version: string | null;
  model: string | null;
  rssi_dbm: number | null;
  uptime_s: number | null;
  free_heap_bytes: number | null;
  ip_address: string | null;
  ssid: string | null;
  weight_g: number | null;
  calibration_error_g: number | null;
  water_temp_c: number | null;
  tds_ppm: number | null;
  turbidity_ntu: number | null;
  battery_pct: number | null;
  distance_cm: number | null;
}

export interface UploadDeviceEvent {
  id: number;
  type: string;
  message: string | null;
  meta: Record<string, unknown> | null;
  created_at: string;
}

export interface TaskBrief {
  id: string;
  deployment_id: string;
  status: string;
  progress: number;
  attempt: number;
  from_version: string | null;
  to_version: string;
  error_code: string | null;
  error_message: string | null;
  created_at: string;
  sent_at: string | null;
  completed_at: string | null;
}

export interface DeviceBusiness {
  drink_count_today: number;
  drink_ml_today: number;
  posture_checks_today: number;
  posture_upright_today: number;
  posture_avg_score_today: number;
  reminder_count_today: number;
  last_reminder_at: string | null;
  last_reminder_scene: string | null;
  last_water_ppm: number | null;
  last_water_at: string | null;
  last_drink_at: string | null;
  last_posture_at: string | null;
}

export interface ActivityItem {
  kind: string;
  at: string;
  title: string;
  detail: string | null;
}

export interface DeviceOwner {
  id: string;
  email: string;
  display_name: string;
  bound_at: string;
}

export interface BindCode {
  bind_code: string;
  created_at: string | null;
}

export interface DeviceDetail extends Device {
  heartbeats: Heartbeat[];
  recent_tasks: TaskBrief[];
  recent_events: UploadDeviceEvent[];
  business: DeviceBusiness;
  recent_activity: ActivityItem[];
  owner: DeviceOwner | null;
  bind_code: string | null;
  bind_code_set_at: string | null;
  /** 已关联的摄像头设备完整对象；未关联为 null。 */
  camera: Device | null;
}

export interface AppUserDevice {
  id: string;
  name: string;
  online: boolean;
}

export interface AppUser {
  id: string;
  email: string;
  display_name: string;
  is_active: boolean;
  last_login_at: string | null;
  created_at: string;
  device_count: number;
  devices: AppUserDevice[];
}

export interface AppUserBinding {
  device_id: string;
  name: string;
  online: boolean;
  bound_at: string;
}

export interface AppUserDetail extends AppUser {
  bindings: AppUserBinding[];
  active_sessions: number;
}

export interface DeviceEvent {
  id: number;
  device_id: string;
  type: string;
  message: string | null;
  meta: Record<string, unknown> | null;
  created_at: string;
  device_name: string | null;
}

export interface Firmware {
  id: string;
  model: string;
  version: string;
  original_filename: string;
  size_bytes: number;
  sha256: string;
  notes: string | null;
  uploaded_by: string | null;
  created_at: string;
  deleted_at: string | null;
  deployment_count: number;
}

export interface TaskDevice {
  id: string;
  name: string;
  model: string;
  online: boolean;
}

export interface Task {
  id: string;
  deployment_id: string;
  attempt: number;
  status: string;
  progress: number;
  from_version: string | null;
  to_version: string;
  sent_at: string | null;
  started_at: string | null;
  last_report_at: string | null;
  completed_at: string | null;
  error_code: string | null;
  error_message: string | null;
  cancel_requested_at: string | null;
  created_at: string;
  device: TaskDevice | null;
}

export interface Deployment {
  id: string;
  name: string;
  status: string;
  firmware: { id: string; version: string; model: string };
  target: {
    type: string;
    device_ids: string[] | null;
    online_only: boolean;
    exclude_current_version: boolean;
  };
  total_count: number;
  pending_count: number;
  in_progress_count: number;
  success_count: number;
  failed_count: number;
  cancelled_count: number;
  progress_percent: number;
  cancel_requested_at: string | null;
  created_at: string;
  started_at: string | null;
  completed_at: string | null;
  updated_at: string;
}

export interface DeploymentDetail extends Deployment {
  tasks: Task[];
}

export interface ServerEvent {
  id: number;
  device_id: string;
  type: string;
  message: string | null;
  meta: Record<string, unknown> | null;
  created_at: string;
  device_name: string | null;
}

export interface Stats {
  generated_at: string;
  system: {
    mqtt_connected: boolean;
    db_ok: boolean;
    version: string;
    uptime_s: number;
    server_time: string;
  };
  devices: {
    total: number;
    online: number;
    offline: number;
    by_model: { model: string; count: number; online: number }[];
    firmware_versions: { model: string; version: string | null; count: number }[];
  };
  firmwares: {
    total: number;
    latest: { id: string; model: string; version: string; created_at: string }[];
  };
  deployments: {
    total: number;
    running: number;
    success_24h: number;
    failed_24h: number;
  };
  tasks: {
    pending: number;
    in_progress: number;
    success_24h: number;
    failed_24h: number;
  };
  recent_events: DeviceEvent[];
}

export interface AuditLog {
  id: number;
  actor_username: string | null;
  action: string;
  target_type: string | null;
  target_id: string | null;
  detail: Record<string, unknown> | null;
  ip_address: string | null;
  user_agent: string | null;
  created_at: string;
}

export interface OnboardingInfo {
  mqtt_host: string;
  mqtt_port: number;
  mqtt_ws_url: string;
  mqtt_ws_path: string;
  mqtt_auth: string;
  provisioning_model: string;
  topic_prefix: string;
  topics: Record<string, string>;
  api_base: string;
  activation_api: string;
  app_api_base: string;
  app_mqtt_ws_url: string;
  app_auth: string;
  app_state_topic: string;
  app_bind_required: boolean;
}

export interface ProvisioningTask {
  task_id: string;
  device_id: string;
  device_name: string | null;
  device_status: string | null;
  model: string;
  status: string;
  result: string | null;
  fw_version: string | null;
  firmware_sha256: string | null;
  station_id: string | null;
  error: string | null;
  created_by: string | null;
  created_at: string;
  fetched_at: string | null;
  flashed_at: string | null;
}

export interface ProvisioningTaskCreated {
  task_id: string;
  device_id: string;
  model: string;
  status: string;
  rework: boolean;
}

export interface Station {
  station_id: string;
  name: string;
  status: string;
  user_code: string | null;
  created_at: string;
  expires_at: string | null;
  approved_at: string | null;
  last_used_at: string | null;
  revoked_at: string | null;
}

/** 临时测试页：邮箱验证码发送记录（含明文验证码）。 */
export interface EmailCodeRecord {
  id: number;
  email: string;
  purpose: string;
  code: string | null;
  status: "valid" | "expired" | "used";
  attempts: number;
  expires_at: string;
  consumed_at: string | null;
  created_at: string;
  requested_ip: string | null;
}
