import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../models/drink.dart';
import '../services/clock.dart';
import '../services/mock/mock_seed.dart';
import '../services/repositories/smart_bottle_repository.dart';
import '../utils/date_formats.dart';
import 'dependency_providers.dart';

@immutable
class DrinkState {
  const DrinkState({required this.days, required this.selectedIndex});

  final List<DrinkDay> days;
  final int selectedIndex;

  int get todayIndex => days.length - 1;

  DrinkDay get selectedDay => days[selectedIndex];

  bool get canGoBack => selectedIndex > 0;

  bool get canGoForward => selectedIndex < days.length - 1;

  List<int> get weekCounts =>
      days.map((day) => day.drankCount).toList(growable: false);

  List<DrinkDay> get lastSevenDays => days;

  DrinkState copyWith({List<DrinkDay>? days, int? selectedIndex}) {
    return DrinkState(
      days: days ?? this.days,
      selectedIndex: selectedIndex ?? this.selectedIndex,
    );
  }
}

class DrinkNotifier extends StateNotifier<DrinkState> {
  DrinkNotifier(this._repository, this._clock, List<DrinkDay> initialDays)
    : super(
        DrinkState(days: initialDays, selectedIndex: initialDays.length - 1),
      );

  final SmartBottleRepository _repository;
  final Clock _clock;

  void setSelectedIndex(int index) {
    final clamped = index.clamp(0, state.days.length - 1);
    state = state.copyWith(selectedIndex: clamped);
  }

  void goBack() {
    if (state.canGoBack) {
      state = state.copyWith(selectedIndex: state.selectedIndex - 1);
    }
  }

  void goForward() {
    if (state.canGoForward) {
      state = state.copyWith(selectedIndex: state.selectedIndex + 1);
    }
  }

  void addEvent(DrinkEvent event) {
    final days = [...state.days];
    final today = days[state.todayIndex];
    days[state.todayIndex] = today.addEvent(event);
    state = state.copyWith(days: days);
  }

  void clearToday() {
    final days = [...state.days];
    final today = days[state.todayIndex];
    days[state.todayIndex] = DrinkDay(
      date: today.date,
      goalAtDay: today.goalAtDay,
      events: const [],
    );
    state = state.copyWith(days: days);
  }

  Future<void> refresh() async {
    final days = await _repository.loadDrinkDays();
    state = DrinkState(days: days, selectedIndex: days.length - 1);
  }

  void replaceDays(List<DrinkDay> days) {
    if (days.isEmpty) return;
    state = DrinkState(days: days, selectedIndex: days.length - 1);
  }

  void replaceToday(DateTime date, List<DrinkEvent> events) {
    final days = [...state.days];
    final index = days.indexWhere(
      (day) => dateOnly(day.date) == dateOnly(date),
    );
    if (index >= 0) {
      days[index] = DrinkDay(
        date: days[index].date,
        goalAtDay: days[index].goalAtDay,
        events: events,
      );
    } else {
      days.add(DrinkDay(date: dateOnly(date), goalAtDay: 8, events: events));
      if (days.length > 7) days.removeAt(0);
    }
    days.sort((a, b) => a.date.compareTo(b.date));
    final selected = days.indexWhere(
      (day) => dateOnly(day.date) == dateOnly(state.selectedDay.date),
    );
    state = DrinkState(
      days: days,
      selectedIndex: selected < 0 ? days.length - 1 : selected,
    );
  }

  DateTime get today => dateOnly(_clock.now());
}

final drinkProvider = StateNotifierProvider<DrinkNotifier, DrinkState>((ref) {
  final repository = ref.watch(repositoryProvider);
  final clock = ref.watch(clockProvider);
  final List<DrinkDay> initial;
  if (ApiConfig.useMock) {
    initial = MockSeed.drinkDays(clock.now());
  } else {
    final today = dateOnly(clock.now());
    initial = List<DrinkDay>.generate(
      7,
      (index) => DrinkDay.empty(today.subtract(Duration(days: 6 - index))),
    );
  }
  return DrinkNotifier(repository, clock, initial);
});
