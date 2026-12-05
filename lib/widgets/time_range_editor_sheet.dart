import 'package:flutter/material.dart';

import '../models/time_range.dart';
import '../theme/app_tokens.dart';
import 'app_button.dart';
import 'app_list.dart';
import 'app_toast.dart';

Future<List<TimeRange>?> showTimeRangeEditorSheet(
  BuildContext context, {
  required String title,
  required List<TimeRange> ranges,
  bool single = false,
}) {
  return showModalBottomSheet<List<TimeRange>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _TimeRangeEditorSheet(
      title: title,
      initialRanges: ranges,
      single: single,
    ),
  );
}

class _TimeRangeEditorSheet extends StatefulWidget {
  const _TimeRangeEditorSheet({
    required this.title,
    required this.initialRanges,
    required this.single,
  });

  final String title;
  final List<TimeRange> initialRanges;
  final bool single;

  @override
  State<_TimeRangeEditorSheet> createState() => _TimeRangeEditorSheetState();
}

class _TimeRangeEditorSheetState extends State<_TimeRangeEditorSheet> {
  late List<TimeRange> _ranges = [...widget.initialRanges];

  Future<TimeRange?> _pickRange({TimeRange? initial}) async {
    final start = await showTimePicker(
      context: context,
      initialTime: initial?.startTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (start == null || !mounted) return null;
    final end = await showTimePicker(
      context: context,
      initialTime: initial?.endTime ?? const TimeOfDay(hour: 12, minute: 0),
    );
    if (end == null || !mounted) return null;
    final range = TimeRange.fromTimes(start, end);
    if (!range.isValid) {
      showAppToast(context, '开始时间必须早于结束时间，本期不支持跨零点');
      return null;
    }
    return range;
  }

  Future<void> _add() async {
    if (widget.single && _ranges.isNotEmpty) {
      showAppToast(context, '最多只能设置一段');
      return;
    }
    if (_ranges.length >= 5) {
      showAppToast(context, '最多 5 段');
      return;
    }
    final range = await _pickRange();
    if (range == null || !mounted) return;
    final merged = mergeTimeRanges([..._ranges, range]);
    if (merged.length > 5) {
      showAppToast(context, '合并后超过 5 段，删一段再试');
      return;
    }
    setState(() => _ranges = merged);
  }

  Future<void> _edit(int index) async {
    final range = await _pickRange(initial: _ranges[index]);
    if (range == null || !mounted) return;
    final next = [..._ranges]..removeAt(index);
    final merged = mergeTimeRanges([...next, range]);
    if (merged.length > 5) {
      showAppToast(context, '合并后超过 5 段，删一段再试');
      return;
    }
    setState(() => _ranges = merged);
  }

  void _remove(int index) {
    setState(() => _ranges = [..._ranges]..removeAt(index));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        18 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: tokens.isMinimal
            ? BorderRadius.zero
            : const BorderRadius.vertical(top: Radius.circular(22)),
        border: tokens.isMinimal
            ? Border(top: BorderSide(color: tokens.line))
            : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Icon(Icons.close, size: 20, color: tokens.sub),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.single ? '最多一段；时段内不播提醒，事件照常记录。' : '最多 5 段，不支持跨零点；重叠会自动合并。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: _ranges.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        '未设置',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : AppList(
                      children: [
                        for (var i = 0; i < _ranges.length; i++)
                          AppListRow(
                            title: _ranges[i].label,
                            isLast: i == _ranges.length - 1,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                GestureDetector(
                                  onTap: () => _edit(i),
                                  behavior: HitTestBehavior.opaque,
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                      color: tokens.sub,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => _remove(i),
                                  behavior: HitTestBehavior.opaque,
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                      color: tokens.bad,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          AppButton(
            label: '添加时段',
            variant: AppButtonVariant.ghost,
            onPressed:
                (widget.single && _ranges.isNotEmpty) || _ranges.length >= 5
                ? null
                : _add,
            expand: true,
          ),
          const SizedBox(height: 8),
          AppButton(
            label: '完成',
            onPressed: () => Navigator.of(context).pop(_ranges),
            expand: true,
          ),
        ],
      ),
    );
  }
}
