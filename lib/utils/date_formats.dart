const List<String> _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

DateTime dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String formatMonthDay(DateTime date) => '${date.month}月${date.day}日';

String formatDateShort(DateTime date) =>
    '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String formatWeekday(DateTime date) => _weekdays[date.weekday - 1];

String formatWeekdayShort(DateTime date) =>
    _weekdays[date.weekday - 1].substring(1);

String formatClock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

String formatDateTime(DateTime time) =>
    '${formatDateShort(time)} ${formatClock(time)}';

String greetingFor(DateTime now) {
  if (now.hour < 12) return '早上好';
  if (now.hour < 18) return '下午好';
  return '晚上好';
}
