import 'package:flutter/cupertino.dart';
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
  return showCupertinoModalPopup<List<TimeRange>>(
    context: context,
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
    final start = await _pickTime(
      initial?.startTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (start == null || !mounted) return null;
    final end = await _pickTime(
      initial?.endTime ?? const TimeOfDay(hour: 12, minute: 0),
    );
    if (end == null || !mounted) return null;
    final range = TimeRange.fromTimes(start, end);
    if (!range.isValid) {
      showAppToast(context, '开始时间必须早于结束时间，本期不支持跨零点', tone: AppToastTone.error);
      return null;
    }
    return range;
  }

  Future<TimeOfDay?> _pickTime(TimeOfDay initial) {
    var selected = DateTime(2026, 1, 1, initial.hour, initial.minute);
    return showCupertinoModalPopup<TimeOfDay>(
      context: context,
      builder: (popupContext) => Container(
        width: double.infinity,
        height: 280 + MediaQuery.viewPaddingOf(popupContext).bottom,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewPaddingOf(popupContext).bottom,
        ),
        decoration: BoxDecoration(
          color: CupertinoColors.systemBackground.resolveFrom(popupContext),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                CupertinoButton(
                  onPressed: () => Navigator.of(popupContext).pop(),
                  child: const Text('取消'),
                ),
                const Spacer(),
                CupertinoButton(
                  onPressed: () => Navigator.of(
                    popupContext,
                  ).pop(TimeOfDay.fromDateTime(selected)),
                  child: const Text('完成'),
                ),
              ],
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                use24hFormat: true,
                initialDateTime: selected,
                onDateTimeChanged: (value) => selected = value,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _add() async {
    if (widget.single && _ranges.isNotEmpty) {
      showAppToast(context, '最多只能设置一段', tone: AppToastTone.warning);
      return;
    }
    if (_ranges.length >= 5) {
      showAppToast(context, '最多 5 段', tone: AppToastTone.warning);
      return;
    }
    final range = await _pickRange();
    if (range == null || !mounted) return;
    final merged = mergeTimeRanges([..._ranges, range]);
    if (merged.length > 5) {
      showAppToast(context, '合并后超过 5 段，删一段再试', tone: AppToastTone.warning);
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
      showAppToast(context, '合并后超过 5 段，删一段再试', tone: AppToastTone.warning);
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
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        18 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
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
                behavior: HitTestBehavior.opaque,
                child: Semantics(
                  button: true,
                  label: '关闭',
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      CupertinoIcons.xmark,
                      size: 20,
                      color: tokens.sub,
                    ),
                  ),
                ),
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
                                  child: Semantics(
                                    button: true,
                                    label: '编辑时段',
                                    child: SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: Icon(
                                        CupertinoIcons.pencil,
                                        size: 18,
                                        color: tokens.sub,
                                      ),
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => _remove(i),
                                  behavior: HitTestBehavior.opaque,
                                  child: Semantics(
                                    button: true,
                                    label: '删除时段',
                                    child: SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: Icon(
                                        CupertinoIcons.trash,
                                        size: 18,
                                        color: tokens.bad,
                                      ),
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
