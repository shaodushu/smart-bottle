/// 两套视觉：互动版（默认）与极简版。
enum AppDesignMode {
  vibe,
  minimal;

  String get label => this == AppDesignMode.vibe ? '互动版' : '极简版';

  static AppDesignMode fromName(String? name) {
    return AppDesignMode.values.firstWhere(
      (mode) => mode.name == name,
      orElse: () => AppDesignMode.vibe,
    );
  }
}
