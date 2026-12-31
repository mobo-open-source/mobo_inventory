import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import '../../main.dart';
import '../../shared/widgets/dialogs/rating_dialog.dart';
import '../theme/app_theme.dart';

/// Decides when to ask the user to rate the app.
///
/// The rating dialog is offered once the user has opened the app
/// [_thresholdOpens] times, logged [_thresholdEvents] significant events, or
/// used the app for [_thresholdDays] days, whichever comes first.
///
/// Showing the dialog writes no cooldown, only the user's answer does. "Rate"
/// (4 or 5 stars) stops future prompts, a low rating postpones them by 180
/// days, and dismissing the dialog lets it come back on the next launch.
class ReviewService {
  static final ReviewService _instance = ReviewService._internal();

  factory ReviewService() => _instance;

  ReviewService._internal();

  final InAppReview _inAppReview = InAppReview.instance;

  static const String _keyOpenCount = 'review_open_count';
  static const String _keyEventCount = 'review_event_count';
  static const String _keyFirstOpenDate = 'review_first_open_date';
  static const String _keyNextAllowedDate = 'review_next_allowed_date';
  static const String _keyNeverAskAgain = 'review_never_ask_again';

  static const int _thresholdOpens = 5;
  static const int _thresholdEvents = 5;
  static const int _thresholdDays = 5;

  bool _wasRequestedThisRun = false;

  /// This run's open tracking. Kept so that a launch is counted once, and so
  /// that [checkAndShowRating] can wait for the count.
  Future<void>? _openTracking;

  /// Counts this launch. Later calls in the same run do nothing.
  Future<void> trackAppOpen() => _openTracking ??= _trackAppOpen();

  /// Records the date of the first launch and adds one to the launch count.
  Future<void> _trackAppOpen() async {
    final prefs = await SharedPreferences.getInstance();

    if (!prefs.containsKey(_keyFirstOpenDate)) {
      await prefs.setInt(
        _keyFirstOpenDate,
        DateTime.now().millisecondsSinceEpoch,
      );
    }

    int currentOpens = prefs.getInt(_keyOpenCount) ?? 0;
    currentOpens++;
    await prefs.setInt(_keyOpenCount, currentOpens);
  }

  /// Counts an action that shows the user is getting value from the app.
  Future<void> trackSignificantEvent() async {
    final prefs = await SharedPreferences.getInstance();

    int currentEvents = prefs.getInt(_keyEventCount) ?? 0;
    currentEvents++;
    await prefs.setInt(_keyEventCount, currentEvents);
  }

  /// Shows the rating dialog on [context] when a threshold is reached. At most
  /// once per run, and never after "Rate" or during a cooldown.
  Future<void> _checkAndRequestReview(
    SharedPreferences prefs, [
    BuildContext? context,
  ]) async {
    if (_wasRequestedThisRun) {
      return;
    }

    if (prefs.getBool(_keyNeverAskAgain) ?? false) {
      return;
    }

    int? nextAllowedEpoch = prefs.getInt(_keyNextAllowedDate);
    if (nextAllowedEpoch != null) {
      final nextAllowedDate = DateTime.fromMillisecondsSinceEpoch(
        nextAllowedEpoch,
      );
      if (DateTime.now().isBefore(nextAllowedDate)) {
        return;
      }
    }

    if (await _inAppReview.isAvailable()) {
      bool shouldRequest = false;

      int openCount = prefs.getInt(_keyOpenCount) ?? 0;
      if (openCount >= _thresholdOpens) {
        shouldRequest = true;
      }

      int eventCount = prefs.getInt(_keyEventCount) ?? 0;
      if (eventCount >= _thresholdEvents) {
        shouldRequest = true;
      }

      int? firstOpenEpoch = prefs.getInt(_keyFirstOpenDate);
      if (firstOpenEpoch != null) {
        final firstOpenDate = DateTime.fromMillisecondsSinceEpoch(
          firstOpenEpoch,
        );
        final diff = DateTime.now().difference(firstOpenDate).inDays;
        if (diff >= _thresholdDays) {
          shouldRequest = true;
        }
      }

      if (shouldRequest) {
        // Without a screen it is left out this time, rather than shown over a
        // transition.
        if (context != null && context.mounted) {
          _wasRequestedThisRun = true;

          CustomRatingDialog.show(context);
        }
      }
    }
  }

  /// Holds back the rating dialog for [duration].
  Future<void> postponeReview(Duration duration) async {
    final prefs = await SharedPreferences.getInstance();
    final nextAllowedDate = DateTime.now().add(duration);
    await prefs.setInt(
      _keyNextAllowedDate,
      nextAllowedDate.millisecondsSinceEpoch,
    );
  }

  /// Counts this launch and shows the rating dialog when it is due.
  Future<void> checkAndShowRating(BuildContext context) async {
    // Counted before the check, so the dialog appears on the Nth launch
    // whichever caller runs first.
    await trackAppOpen();

    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return;
    await _checkAndRequestReview(prefs, context);
  }

  /// Asks the store for its own review dialog and postpones the app's by 30
  /// days.
  ///
  /// Opens the store listing when the store dialog is not available. The stores
  /// limit how often their dialog appears and do not report when it was not
  /// shown.
  Future<void> forceRequestReview() async {
    await postponeReview(const Duration(days: 30));

    scaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: const Text('Requesting store review...'),
        duration: const Duration(seconds: 2),
        backgroundColor: StatusColors.blue,
      ),
    );

    try {
      if (await _inAppReview.isAvailable()) {
        _wasRequestedThisRun = true;

        await Future.delayed(const Duration(milliseconds: 2500));

        await _inAppReview.requestReview();
      } else {
        await openStoreListing();
      }
    } catch (e) {
      await openStoreListing();
    }
  }

  /// Opens the app's page in the store. Failures are ignored.
  Future<void> openStoreListing() async {
    try {
      await _inAppReview.openStoreListing();
    } catch (_) {
      // No store on this device.
    }
  }

  /// Opens the mail app with a feedback message for a low rating.
  Future<void> sendEmailFeedback(double rating, String comment) async {
    try {
      final Uri emailLaunchUri = Uri(
        scheme: 'mailto',
        path: 'cybroplay@gmail.com',

        query: encodeQueryParameters(<String, String>{
          'subject':
              'Feedback for Mobo Inventory for Odoo (${rating.toInt()} Stars)',
          'body':
              'Rating: ${rating.toInt()}/5\n\nComment:\n$comment\n\n---\nSent from Mobo Inventory for Odoo',
        }),
      );

      if (await canLaunchUrl(emailLaunchUri)) {
        await launchUrl(emailLaunchUri);
      }
    } catch (_) {
      // No email app on this device.
    }
  }

  /// Encodes [params] for a `mailto:` link, with spaces as `%20`. [Uri] would
  /// write them as `+`, which mail apps show as typed.
  String? encodeQueryParameters(Map<String, String> params) {
    return params.entries
        .map(
          (MapEntry<String, String> e) =>
              '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
        )
        .join('&');
  }

  /// Stops the rating dialog for good.
  Future<void> neverAskAgain() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyNeverAskAgain, true);
  }
}
