import type { ThemeConfig } from "antd";

export const brand = {
  accent: "#2F6BFF",
  accentSoft: "#EAF0FF",
  orange: "#FF7A45",
  appBg: "#F4F7FC",
  card: "#FFFFFF",
  text: "#131A26",
  muted: "#7D8899",
  line: "#E7EDF6",
  good: "#12B76A",
  warn: "#F79009",
  bad: "#F04438",
};

export const antdTheme: ThemeConfig = {
  token: {
    colorPrimary: brand.accent,
    colorInfo: brand.accent,
    colorSuccess: brand.good,
    colorWarning: brand.warn,
    colorError: brand.bad,
    colorBgLayout: brand.appBg,
    colorBgContainer: brand.card,
    colorText: brand.text,
    colorTextSecondary: brand.muted,
    colorBorderSecondary: brand.line,
    borderRadius: 12,
    borderRadiusLG: 18,
    controlHeight: 40,
    fontFamily:
      '-apple-system, BlinkMacSystemFont, "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", "Noto Sans SC", sans-serif',
  },
  components: {
    Layout: {
      siderBg: "#FFFFFF",
      headerBg: "#FFFFFF",
      bodyBg: brand.appBg,
    },
    Menu: {
      itemSelectedBg: brand.accentSoft,
      itemSelectedColor: brand.accent,
      itemBorderRadius: 12,
      itemMarginInline: 10,
      itemHeight: 44,
    },
    Card: {
      borderRadiusLG: 18,
    },
    Table: {
      headerBg: "#F7FAFF",
      headerColor: brand.muted,
      rowHoverBg: "#F7FAFF",
    },
    Button: {
      borderRadius: 12,
    },
    Tag: {
      borderRadiusSM: 8,
    },
  },
};
