import 'package:flutter/material.dart';
import 'package:flutter_rating_bar/flutter_rating_bar.dart';
import '../../../core/services/review_service.dart';
import '../../../core/theme/app_theme.dart';

/// In-app rating prompt.
///
/// [onGoodReview] runs for 4 or 5 stars and [onBadReview] for fewer; both get
/// the rating and an empty comment. "Skip for Now" runs neither and saves
/// nothing, so the prompt can come back on the next launch.
class CustomRatingDialog extends StatefulWidget {
  final Function(double, String) onGoodReview;
  final Function(double, String) onBadReview;

  const CustomRatingDialog({
    super.key,
    required this.onGoodReview,
    required this.onBadReview,
  });

  @override
  State<CustomRatingDialog> createState() => _CustomRatingDialogState();

  /// Shows the prompt with the app's standard [ReviewService] handling.
  ///
  /// A good rating opens the store review and stops asking. A low one opens an
  /// email with the score and waits six months.
  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return CustomRatingDialog(
          onGoodReview: (rating, comment) async {
            Navigator.pop(context);
            await ReviewService().neverAskAgain();
            await ReviewService().forceRequestReview();
          },

          onBadReview: (rating, comment) async {
            Navigator.pop(context);
            await ReviewService().postponeReview(const Duration(days: 180));
            await ReviewService().sendEmailFeedback(rating, comment);
          },
        );
      },
    );
  }
}

/// Holds the chosen rating, which starts at five stars.
class _CustomRatingDialogState extends State<CustomRatingDialog> {
  double _rating = 5.0;

  void _submit() {
    if (_rating >= 4) {
      widget.onGoodReview(_rating, '');
    } else {
      widget.onBadReview(_rating, '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Inverted in dark mode, where a near-black button would disappear.
    final Color actionBackground = isDark ? Colors.white : AppTheme.dark;
    final Color actionForeground = isDark ? AppTheme.dark : Colors.white;

    return Dialog(
      elevation: 0,
      shadowColor: Colors.transparent,
      backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "How's your experience ?",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : AppTheme.dark,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Your feedback helps us improve\nand serve you better.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                height: 1.4,
                color: AppTheme.secondaryLabelColor(isDark),
              ),
            ),
            const SizedBox(height: 24),

            RatingBar(
              initialRating: _rating,
              minRating: 1,
              itemCount: 5,
              itemSize: 42,
              allowHalfRating: false,
              glow: false,
              itemPadding: const EdgeInsets.symmetric(horizontal: 2),
              ratingWidget: RatingWidget(
                full: const Icon(
                  Icons.star_rounded,
                  color: AppTheme.ratingStar,
                ),
                half: const Icon(
                  Icons.star_half_rounded,
                  color: AppTheme.ratingStar,
                ),
                empty: const Icon(
                  Icons.star_border_rounded,
                  color: AppTheme.ratingStar,
                ),
              ),
              onRatingUpdate: (rating) => setState(() => _rating = rating),
            ),
            const SizedBox(height: 28),

            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _submit,
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  shadowColor: Colors.transparent,
                  backgroundColor: actionBackground,
                  foregroundColor: actionForeground,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'Submit',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 4),

            TextButton(
              onPressed: () => Navigator.pop(context),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.secondaryLabelColor(isDark),
              ),
              child: Text(
                'Skip for Now',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  decoration: TextDecoration.underline,
                  decorationColor: AppTheme.secondaryLabelColor(isDark),
                  color: AppTheme.secondaryLabelColor(isDark),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
