"use client";

import { LockOutlined, UserOutlined } from "@ant-design/icons";
import { App, Button, Form, Input } from "antd";
import { useRouter } from "next/navigation";
import { useState } from "react";

import { setCsrfToken } from "@/lib/api";
import type { AuthResponse } from "@/lib/types";

export default function LoginPage() {
  const router = useRouter();
  const { message } = App.useApp();
  const [loading, setLoading] = useState(false);

  const onFinish = async (values: { username: string; password: string }) => {
    setLoading(true);
    try {
      const response = await fetch("/api/v1/admin/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "include",
        body: JSON.stringify(values),
      });
      if (!response.ok) {
        let detail = "登录失败，请检查账号密码";
        try {
          const body = await response.json();
          if (typeof body.detail === "string") detail = body.detail;
        } catch {
          // ignore
        }
        message.error(detail);
        return;
      }
      const data = (await response.json()) as AuthResponse;
      setCsrfToken(data.csrf_token);
      message.success(`欢迎回来，${data.user.display_name || data.user.username}`);
      router.replace("/");
    } catch {
      message.error("网络异常，请稍后重试");
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="login-shell">
      <section className="login-brand brand-gradient">
        <div>
          <div className="brand-kicker">Smart Bottle · Device Console</div>
          <h1>
            让每一口水，
            <br />
            都有回应。
          </h1>
          <p>
            查看设备在线状态、信号与心跳，上传固件并远程推送升级。
            离线设备上线后会自动补发升级任务。
          </p>
        </div>
        <div>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/brand/mascot_blue.svg" alt="智能水杯" />
          <div className="muted" style={{ fontSize: 12 }}>
            喝一杯水 · 桌面健康助手 · 设备管理后台
          </div>
        </div>
      </section>

      <section className="login-panel">
        <div className="login-card">
          <h2>登录设备后台</h2>
          <div className="hint">使用管理员账号管理设备与固件升级</div>
          <Form
            layout="vertical"
            initialValues={{ username: "admin" }}
            onFinish={onFinish}
            requiredMark={false}
            size="large"
          >
            <Form.Item
              name="username"
              label="账号"
              rules={[{ required: true, message: "请输入账号" }]}
            >
              <Input prefix={<UserOutlined />} placeholder="管理员账号" autoComplete="username" />
            </Form.Item>
            <Form.Item
              name="password"
              label="密码"
              rules={[{ required: true, message: "请输入密码" }]}
            >
              <Input.Password
                prefix={<LockOutlined />}
                placeholder="管理员密码"
                autoComplete="current-password"
              />
            </Form.Item>
            <Button type="primary" htmlType="submit" block loading={loading} style={{ height: 46 }}>
              登录
            </Button>
          </Form>
          <div className="muted" style={{ fontSize: 12, marginTop: 18 }}>
            演示环境使用明文 HTTP，请勿使用真实生产密码。
          </div>
        </div>
      </section>
    </div>
  );
}
