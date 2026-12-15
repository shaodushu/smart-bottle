"use client";

import {
  ApiOutlined,
  AuditOutlined,
  BellOutlined,
  CloudUploadOutlined,
  DashboardOutlined,
  DesktopOutlined,
  KeyOutlined,
  LogoutOutlined,
  RocketOutlined,
  TeamOutlined,
  UserOutlined,
} from "@ant-design/icons";
import { App, Avatar, Button, Dropdown, Layout, Menu, Space, Tag } from "antd";
import type { MenuProps } from "antd";
import { usePathname, useRouter } from "next/navigation";

import { apiPost, clearCsrfToken } from "@/lib/api";
import type { User } from "@/lib/types";

const { Sider, Header, Content } = Layout;

const items: MenuProps["items"] = [
  { key: "/", icon: <DashboardOutlined />, label: "总览" },
  { key: "/devices", icon: <DesktopOutlined />, label: "设备" },
  { key: "/users", icon: <TeamOutlined />, label: "用户" },
  { key: "/firmwares", icon: <CloudUploadOutlined />, label: "固件" },
  { key: "/deployments", icon: <RocketOutlined />, label: "升级部署" },
  { key: "/events", icon: <BellOutlined />, label: "设备事件" },
  { key: "/audit", icon: <AuditOutlined />, label: "审计日志" },
  { key: "/onboarding", icon: <ApiOutlined />, label: "设备接入" },
  { key: "/email-codes", icon: <KeyOutlined />, label: "验证码记录" },
];

export default function AppShell({
  user,
  children,
}: {
  user: User;
  children: React.ReactNode;
}) {
  const pathname = usePathname();
  const router = useRouter();
  const { message } = App.useApp();

  const selected =
    (items ?? [])
      .map((item) => String(item?.key))
      .filter((key) => key !== "/" && pathname.startsWith(key))
      .sort((a, b) => b.length - a.length)[0] ?? "/";

  const logout = async () => {
    try {
      await apiPost("/api/v1/admin/auth/logout", {});
    } catch {
      // Session may already be invalid; still send the user to login.
    }
    clearCsrfToken();
    message.success("已退出登录");
    router.replace("/login");
  };

  return (
    <Layout style={{ minHeight: "100vh" }}>
      <Sider
        width={224}
        breakpoint="lg"
        collapsedWidth={0}
        theme="light"
        style={{ borderRight: "1px solid #E7EDF6" }}
      >
        <div className="app-sider-logo">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/brand/mascot_blue.svg" alt="喝一杯水" />
          <div>
            <strong>喝一杯水</strong>
            <span>设备管理后台</span>
          </div>
        </div>
        <Menu
          mode="inline"
          selectedKeys={[selected]}
          items={items}
          style={{ borderInlineEnd: "none", padding: "4px 0" }}
          onClick={({ key }) => router.push(key)}
        />
      </Sider>
      <Layout>
        <Header className="app-header">
          <div className="left">
            <Tag color="blue" style={{ margin: 0 }}>
              设备控制台
            </Tag>
            <span className="muted" style={{ fontSize: 13 }}>
              在线状态 · 固件 · 远程升级
            </span>
          </div>
          <Space size={14}>
            <Dropdown
              menu={{
                items: [
                  {
                    key: "logout",
                    icon: <LogoutOutlined />,
                    label: "退出登录",
                    onClick: logout,
                  },
                ],
              }}
            >
              <Button type="text" style={{ height: 42 }}>
                <Space size={8}>
                  <Avatar size={28} icon={<UserOutlined />} style={{ background: "#2F6BFF" }} />
                  <span>{user.display_name || user.username}</span>
                </Space>
              </Button>
            </Dropdown>
          </Space>
        </Header>
        <Content>
          <div className="app-content">{children}</div>
        </Content>
      </Layout>
    </Layout>
  );
}
