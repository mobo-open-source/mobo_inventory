import 'dart:async';
import 'dart:ui';

/// Runs an action only once calls have paused for [milliseconds], such as a
/// search while the user types.
class Debouncer {
  final int milliseconds;
  Timer? _timer;

  Debouncer({required this.milliseconds});

  /// Schedules [action], replacing any action still waiting.
  void run(VoidCallback action) {
    cancel();
    _timer = Timer(Duration(milliseconds: milliseconds), action);
  }

  /// Drops the waiting action, if any.
  void cancel() {
    _timer?.cancel();
  }

  /// Drops the waiting action; call it from the owner's `dispose`.
  void dispose() {
    _timer?.cancel();
  }
}
