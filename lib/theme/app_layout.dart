/// 间距刻度。页面只使用这里的值，不再散落魔法数。
abstract final class AppSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  /// 页面左右统一内边距。
  static const double page = 20;

  /// 卡片默认内边距。
  static const double card = 16;

  /// 区块之间的间距。
  static const double section = 24;

  /// 列表行最小高度。
  static const double row = 44;
}

/// 圆角刻度。
abstract final class AppRadius {
  static const double card = 16;
  static const double group = 16;
  static const double button = 14;
  static const double small = 10;
  static const double sheet = 20;
  static const double chip = 999;
}

/// 触控与图标尺寸。
abstract final class AppSize {
  /// Apple HIG 最小可点区域。
  static const double minTap = 44;
  static const double icon = 20;
  static const double iconSmall = 16;
  static const double navBar = 44;
  static const double tabBar = 49;
}
