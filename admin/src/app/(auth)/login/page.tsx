"use client";

import { MailOutlined, SafetyOutlined } from "@ant-design/icons";
import { App, Button, Form, Input, Space } from "antd";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";

import { setCsrfToken } from "@/lib/api";
import type { AuthResponse } from "@/lib/types";

type LoginValues = { email: string; code: string };

async function readError(response: Response, fallback: string): Promise<string> {
  try {
    const body = await response.json();
    if (typeof body.detail === "string") return body.detail;
  } catch {
    // ignore non-JSON errors
  }
  return fallback;
}

export default function LoginPage() {
  const router = useRouter();
  const { message } = App.useApp();
  const [form] = Form.useForm<LoginValues>();
  const [loading, setLoading] = useState(false);
  const [sending, setSending] = useState(false);
  const [countdown, setCountdown] = useState(0);
  const timerRef = useRef<ReturnType<typeof setInterval> | null>(null);

  useEffect(() => {
    return () => {
      if (timerRef.current) clearInterval(timerRef.current);
    };
  }, []);

  const startCountdown = (seconds: number) => {
    if (timerRef.current) clearInterval(timerRef.current);
    setCountdown(seconds);
    timerRef.current = setInterval(() => {
      setCountdown((value) => {
        if (value <= 1) {
          if (timerRef.current) clearInterval(timerRef.current);
          timerRef.current = null;
          return 0;
        }
        return value - 1;
      });
    }, 1000);
  };

  const sendCode = async () => {
    let email = "";
    try {
      email = (await form.validateFields(["email"])).email.trim().toLowerCase();
    } catch {
      return;
    }
    setSending(true);
    try {
      const response = await fetch("/api/v1/admin/auth/email-code", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "include",
        body: JSON.stringify({ email }),
      });
      if (!response.ok) {
        message.error(await readError(response, "验证码发送失败，请稍后重试"));
        return;
      }
      startCountdown(60);
      message.success("验证码已发送，请查收管理员邮箱");
    } catch {
      message.error("网络异常，请稍后重试");
    } finally {
      setSending(false);
    }
  };

  const onFinish = async (values: LoginValues) => {
    setLoading(true);
    try {
      const response = await fetch("/api/v1/admin/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "include",
        body: JSON.stringify({
          email: values.email.trim().toLowerCase(),
          code: values.code.trim(),
        }),
      });
      if (!response.ok) {
        message.error(await readError(response, "登录失败，请检查邮箱与验证码"));
        return;
      }
      const data = (await response.json()) as AuthResponse;
      setCsrfToken(data.csrf_token);
      message.success(`欢迎回来，${data.user.display_name || data.user.email || data.user.username}`);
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
          <div className="hint">使用管理员邮箱验证码登录，无需密码</div>
          <Form
            form={form}
            layout="vertical"
            onFinish={onFinish}
            requiredMark={false}
            size="large"
          >
            <Form.Item
              name="email"
              label="管理员邮箱"
              rules={[
                { required: true, message: "请输入管理员邮箱" },
                { type: "email", message: "邮箱格式不正确" },
              ]}
            >
              <Input
                prefix={<MailOutlined />}
                placeholder="admin@example.com"
                autoComplete="email"
              />
            </Form.Item>
            <Form.Item label="邮箱验证码" required>
              <Space.Compact block>
                <Form.Item
                  name="code"
                  noStyle
                  rules={[
                    { required: true, message: "请输入邮箱验证码" },
                    { pattern: /^\d{6}$/, message: "验证码为 6 位数字" },
                  ]}
                >
                  <Input
                    prefix={<SafetyOutlined />}
                    placeholder="6 位数字验证码"
                    autoComplete="one-time-code"
                    maxLength={6}
                    inputMode="numeric"
                  />
                </Form.Item>
                <Button
                  loading={sending}
                  disabled={countdown > 0}
                  onClick={sendCode}
                  style={{ width: 124 }}
                >
                  {countdown > 0 ? `${countdown}s 后重发` : "获取验证码"}
                </Button>
              </Space.Compact>
            </Form.Item>
            <Button type="primary" htmlType="submit" block loading={loading} style={{ height: 46 }}>
              登录
            </Button>
          </Form>
          <div className="muted" style={{ fontSize: 12, marginTop: 18 }}>
            验证码默认 10 分钟内有效，仅可使用一次；请勿转发给他人。
          </div>
        </div>
      </section>
    </div>
  );
}
