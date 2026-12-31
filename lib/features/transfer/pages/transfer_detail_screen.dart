import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_inv_app/core/routing/app_routes.dart';
import 'package:provider/provider.dart';
import '../../../core/const/app_colors.dart';
import '../../../core/exceptions/app_exceptions.dart';
import '../../../core/odoo/odoo_datetime.dart';
import '../../../core/services/access_rights_service.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/transfer_provider.dart';
import '../models/transfer_model.dart';
import '../utils/transfer_state_helper.dart';
import '../../../shared/widgets/cards/status_info_card.dart';
import '../../../shared/widgets/snackbars/custom_snackbar.dart';
import '../../../shared/widgets/dialogs/common_dialog.dart';
import '../../dashboard/providers/last_opened_provider.dart';
import '../../../shared/widgets/loaders/shimmer_skeleton.dart';
import '../../../core/services/review_service.dart';
import '../../../shared/widgets/section_heading_divider.dart';
import '../../../main.dart';

/// Shows one transfer with its locations and products, and the actions its
/// state and the user's access rights allow: edit, confirm, validate, cancel.
class TransferDetailScreen extends StatefulWidget {
  final InternalTransfer transfer;

  const TransferDetailScreen({super.key, required this.transfer});

  @override
  State<TransferDetailScreen> createState() => _TransferDetailScreenState();
}

/// Loads the transfer and runs its footer actions.
class _TransferDetailScreenState extends State<TransferDetailScreen> {
  bool _isLoading = false;

  /// The footer action in progress: `'todo'`, `'validate'`, `'cancel'` or null.
  ///
  /// Its button shows the dot wave and the others are disabled.
  String? _busyAction;
  InternalTransfer? _currentTransfer;

  @override
  void initState() {
    super.initState();
    _currentTransfer = widget.transfer;

    _isLoading = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDetails();
    });
  }

  /// Reads the transfer with its moves and records it as recently opened.
  Future<void> _loadDetails() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    final provider = context.read<TransferProvider>();
    final transfer = await provider.fetchTransferDetails(widget.transfer.id!);
    if (transfer != null && mounted) {
      setState(() => _currentTransfer = transfer);

      context.read<LastOpenedProvider>().trackTransferAccess(
        transferId: transfer.id.toString(),
        transferName: transfer.name,
        state: transfer.state,
        transferData: transfer.toJson(),
      );
    }
    if (mounted) setState(() => _isLoading = false);
  }

  /// Opens the edit form and reloads the transfer once it was saved.
  Future<void> _editTransfer() async {
    if (_currentTransfer == null) return;

    final result = await context.pushNamed(
      AppRoutes.transferForm,
      extra: _currentTransfer,
    );

    if (result != null && mounted) {
      await _loadDetails();
      if (!mounted) return;

      if (result is Map && result['success'] == true) {
        final message = result['message'] ?? 'Transfer updated successfully';
        CustomSnackbar.showSuccess(context, message);
      }
    }
  }

  /// Confirms the draft transfer after asking the user.
  Future<void> _markAsTodo() async {
    final moveLines = _currentTransfer?.moveLines;
    if (moveLines == null || moveLines.isEmpty) {
      CustomSnackbar.showWarning(
        context,
        'Please add at least one product to the transfer before marking as todo',
      );
      return;
    }

    final confirm = await _showConfirmDialog(
      'Mark as Todo',
      'This will confirm the transfer and mark it as ready to process. Continue?',
      'Mark as Todo',
      StatusColors.blue,
    );

    if (confirm == true && mounted) {
      setState(() => _busyAction = 'todo');

      try {
        final provider = context.read<TransferProvider>();
        await provider.markAsTodo(_currentTransfer!.id!);

        if (mounted) {
          _showMessage('Transfer marked as todo successfully');
          await _loadDetails();
        }
      } catch (e) {
        if (mounted) {
          String errorMessage = 'Failed to mark as todo';
          final errorStr = e.toString();

          if (errorStr.contains('message:')) {
            final match = RegExp(r'message:\s*([^,}]+)').firstMatch(errorStr);
            if (match != null) {
              errorMessage = match.group(1)?.trim() ?? errorMessage;
            }
          }

          _showMessage(errorMessage, isError: true);
        }
      } finally {
        if (mounted) setState(() => _busyAction = null);
      }
    }
  }

  /// Validates the transfer after asking the user.
  Future<void> _validateTransfer() async {
    final moveLines = _currentTransfer?.moveLines;
    if (moveLines == null || moveLines.isEmpty) {
      CustomSnackbar.showWarning(
        context,
        'Cannot validate: No products in this transfer',
      );
      return;
    }

    if (!TransferStateHelper.canValidate(_currentTransfer?.state)) {
      CustomSnackbar.showWarning(
        context,
        'Transfer must be confirmed before validation',
      );
      return;
    }

    final confirm = await _showConfirmDialog(
      'Validate Transfer',
      'This will process and complete the transfer. This action cannot be undone. Continue?',
      'Validate',
      StatusColors.green,
    );

    if (confirm == true && mounted) {
      setState(() => _busyAction = 'validate');

      try {
        final provider = context.read<TransferProvider>();
        await provider.validateTransfer(_currentTransfer!.id!);

        if (mounted) {
          _showMessage('Transfer validated successfully');
          await _loadDetails();

          ReviewService().trackSignificantEvent();
          // The success snackbar is a dialog route: it must close itself before
          // the rating dialog opens, or its timer pops the wrong route.
          Future.delayed(const Duration(milliseconds: 3500), () {
            final targetContext = navigatorKey.currentContext;
            if (targetContext != null && targetContext.mounted) {
              ReviewService().checkAndShowRating(targetContext);
            }
          });
        }
      } catch (e) {
        if (mounted) {
          // Odoo's own text; the top-level JSON-RPC message is only the
          // generic "Odoo Server Error".
          final errorMessage = e is AppException
              ? e.message
              : OdooErrorMapper.toUserMessage(e);

          _showMessage(errorMessage, isError: true);
        }
      } finally {
        if (mounted) setState(() => _busyAction = null);
      }
    }
  }

  /// Cancels the transfer after asking the user.
  Future<void> _cancelTransfer() async {
    if (!TransferStateHelper.canCancel(_currentTransfer?.state)) {
      if (_currentTransfer?.state == 'done') {
        CustomSnackbar.showWarning(
          context,
          'Cannot cancel: Transfer is already completed',
        );
      } else {
        CustomSnackbar.showInfo(context, 'Transfer is already cancelled');
      }
      return;
    }

    final confirm = await _showConfirmDialog(
      'Cancel Transfer',
      'Are you sure you want to cancel this transfer? This action cannot be undone.',
      'Yes, Cancel',
      StatusColors.red,
    );

    if (confirm == true && mounted) {
      setState(() => _busyAction = 'cancel');

      try {
        final provider = context.read<TransferProvider>();
        await provider.cancelInternalTransfer(_currentTransfer!.id!);

        if (mounted) {
          _showMessage('Transfer cancelled successfully');
          await _loadDetails();
        }
      } catch (e) {
        if (mounted) {
          String errorMessage = 'Failed to cancel transfer';
          final errorStr = e.toString();

          if (errorStr.contains('message:')) {
            final match = RegExp(r'message:\s*([^,}]+)').firstMatch(errorStr);
            if (match != null) {
              errorMessage = match.group(1)?.trim() ?? errorMessage;
            }
          }

          _showMessage(errorMessage, isError: true);
        }
      } finally {
        if (mounted) setState(() => _busyAction = null);
      }
    }
  }

  /// Asks the user to confirm an action; true when they accept.
  ///
  /// The icon follows from words in [title], and a red [actionColor] styles the
  /// button as destructive.
  Future<bool?> _showConfirmDialog(
    String title,
    String content,
    String actionLabel,
    Color actionColor,
  ) {
    IconData icon;
    final t = title.toLowerCase();
    if (t.contains('cancel')) {
      icon = Icons.warning_amber_rounded;
    } else if (t.contains('validate')) {
      icon = Icons.check_circle_outline;
    } else if (t.contains('todo')) {
      icon = Icons.task_alt;
    } else {
      icon = Icons.info_outline;
    }

    final bool destructive = actionColor == StatusColors.red;

    return showDialog<bool>(
      context: context,
      builder: (ctx) => CommonDialog(
        title: title,
        message: content,
        icon: icon,
        topIconCentered: true,
        secondaryLabel: 'Cancel',
        onSecondary: () => context.pop(false),
        primaryLabel: actionLabel,
        onPrimary: () => context.pop(true),
        destructivePrimary: destructive,
      ),
    );
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    if (isError) {
      CustomSnackbar.showError(context, message);
    } else {
      CustomSnackbar.showSuccess(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    final transfer = _currentTransfer ?? widget.transfer;
    final access = context.watch<AccessRightsService>();
    final showEdit =
        TransferStateHelper.canEdit(transfer.state) &&
        TransferStateHelper.hasEditRights(access);
    final showCancel =
        TransferStateHelper.canCancel(transfer.state) &&
        TransferStateHelper.hasWriteRights(access);
    final showMarkAsTodo =
        TransferStateHelper.canMarkAsTodo(transfer.state) &&
        TransferStateHelper.hasWriteRights(access);
    final showValidate =
        TransferStateHelper.canValidate(transfer.state) &&
        TransferStateHelper.hasValidateRights(access);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: Icon(
            HugeIcons.strokeRoundedArrowLeft01,
            color: isDark ? Colors.white : Colors.black,
          ),
        ),
        title: Text(
          'Transfer Details',
          style: TextStyle(
            color: isDark ? Colors.white : Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (showEdit)
            // Lines the icon up with the body cards below it.
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: IconButton(
                icon: Icon(
                  HugeIcons.strokeRoundedPencilEdit02,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
                onPressed: _isLoading ? null : _editTransfer,
                tooltip: 'Edit',
              ),
            ),
        ],
      ),
      body: _isLoading
          ? _buildSkeleton(isDark, theme)
          : RefreshIndicator(
              onRefresh: _loadDetails,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    StatusInfoCard(
                      title: transfer.name,
                      subtitle: transfer.pickingTypeName ?? 'Internal',
                      statusLabel: TransferStateHelper.getStateLabel(
                        transfer.state,
                      ),
                      statusColor: TransferStateHelper.getStateColor(
                        transfer.state,
                      ),
                      fields: [
                        StatusInfoField(
                          icon: HugeIcons.strokeRoundedCalendar03,
                          label: 'Scheduled Date',
                          value: transfer.scheduledDate == null
                              ? '-'
                              : _formatDate(transfer.scheduledDate!),
                        ),
                        StatusInfoField(
                          icon: HugeIcons.strokeRoundedPackage,
                          label: 'Products',
                          value: '${transfer.moveLines.length}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    _buildInfoCard(
                      isDark,
                      children: [
                        Text(
                          'Locations',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                        const SectionHeadingDivider(gapBelow: 16, bleed: 20),
                        _buildDetailRow(
                          'From',
                          transfer.locationName ?? 'Unknown',
                          isDark,
                        ),
                        const SizedBox(height: 4),
                        _buildDetailRow(
                          'To',
                          transfer.locationDestName ?? 'Unknown',
                          isDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    _buildInfoCard(
                      isDark,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Products',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: primaryColor,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${transfer.moveLines.length}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SectionHeadingDivider(gapBelow: 16, bleed: 20),
                        if (transfer.moveLines.isEmpty)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'No products',
                                style: TextStyle(
                                  color: isDark
                                      ? Colors.grey[400]
                                      : Colors.grey[600],
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          )
                        else
                          ...transfer.moveLines.map((line) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: primaryColor.withValues(
                                        alpha: isDark ? 0.2 : 0.1,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      HugeIcons.strokeRoundedPackage,
                                      size: 20,
                                      color: primaryColor,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          line.productName ?? 'Unknown Product',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? Colors.white
                                                : Colors.black87,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Quantity: ${line.quantity}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: isDark
                                                ? Colors.grey[400]
                                                : Colors.grey[600],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
      bottomNavigationBar:
          _isLoading || (!showCancel && !showMarkAsTodo && !showValidate)
          ? null
          : Container(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(context).padding.bottom + 16,
              ),

              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showCancel)
                    Expanded(
                      child: _buildOutlinedButton(
                        label: 'Cancel',
                        onPressed: _cancelTransfer,
                        busyLabel: _busyAction == 'cancel'
                            ? 'Cancelling...'
                            : null,
                      ),
                    ),
                  if (showCancel && (showMarkAsTodo || showValidate))
                    const SizedBox(width: 12),
                  if (showMarkAsTodo)
                    Expanded(
                      child: _buildFilledButton(
                        label: 'Mark as Todo',
                        onPressed: _markAsTodo,
                        busyLabel: _busyAction == 'todo' ? 'Marking...' : null,
                      ),
                    ),
                  if (showValidate)
                    Expanded(
                      child: _buildFilledButton(
                        label: 'Validate',
                        onPressed: _validateTransfer,
                        busyLabel: _busyAction == 'validate'
                            ? 'Validating...'
                            : null,
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildInfoCard(bool isDark, {required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadows.panel(isDark),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, bool isDark) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          flex: 2,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          flex: 3,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            maxLines: 2,
          ),
        ),
      ],
    );
  }

  /// A primary footer button. A non-null [busyLabel] means its action is
  /// running: the label is replaced and led by the dot wave.
  Widget _buildFilledButton({
    required String label,
    required VoidCallback onPressed,
    String? busyLabel,
  }) {
    final theme = Theme.of(context);
    final busy = busyLabel != null;
    return SizedBox(
      height: 48,
      child: ElevatedButton(
        onPressed: _isLoading || _busyAction != null ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: theme.primaryColor,
          foregroundColor: Colors.white,
          // While its action runs the button keeps the brand colour.
          disabledBackgroundColor: busy ? theme.primaryColor : null,
          disabledForegroundColor: busy ? Colors.white : null,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
        child: _buttonContent(
          busy ? busyLabel : label,
          busy: busy,
          waveColor: Colors.white,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  /// The outlined counterpart of [_buildFilledButton].
  Widget _buildOutlinedButton({
    required String label,
    required VoidCallback onPressed,
    String? busyLabel,
  }) {
    final theme = Theme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 48,
      child: OutlinedButton(
        onPressed: _isLoading || _busyAction != null ? null : onPressed,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 12),
          side: BorderSide(color: theme.primaryColor, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
        ),
        child: _buttonContent(
          busyLabel ?? label,
          busy: busyLabel != null,
          waveColor: theme.primaryColor,
          style: TextStyle(
            color: theme.primaryColor,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  /// A footer button's label, led by the dot wave while [busy].
  Widget _buttonContent(
    String text, {
    required bool busy,
    required Color waveColor,
    required TextStyle style,
  }) {
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (!busy) return label;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        LoadingAnimationWidget.staggeredDotsWave(color: waveColor, size: 20),
        const SizedBox(width: 8),
        Flexible(child: label),
      ],
    );
  }

  String _formatDate(String dateStr) {
    final date = parseOdooDateTime(dateStr);
    return date == null ? dateStr : '${date.day}/${date.month}/${date.year}';
  }

  Widget _buildSkeleton(bool isDark, ThemeData theme) {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSkeletonCard(
            isDark,
            children: const [
              SkeletonLine(width: 140, height: 18),
              SizedBox(height: 16),
              SkeletonLine(width: 200),
              SizedBox(height: 8),
              SkeletonLine(width: 160),
              SizedBox(height: 8),
              SkeletonLine(width: 120),
            ],
          ),
          const SizedBox(height: 16),
          _buildSkeletonCard(
            isDark,
            children: const [
              SkeletonLine(width: 120, height: 18),
              SizedBox(height: 16),
              SkeletonLine(width: double.infinity),
              SizedBox(height: 8),
              SkeletonLine(width: double.infinity),
            ],
          ),
          const SizedBox(height: 16),
          _buildSkeletonCard(
            isDark,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [
                  SkeletonLine(width: 120, height: 18),
                  SkeletonBox(height: 20, width: 40),
                ],
              ),
              const SizedBox(height: 16),

              for (int i = 0; i < 3; i++) ...[
                Row(
                  children: const [
                    SkeletonBox(
                      height: 36,
                      width: 36,
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                    ),
                    SizedBox(width: 12),
                    Expanded(child: SkeletonLine()),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSkeletonCard(bool isDark, {required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadows.panel(isDark),
      ),
      child: Shimmer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}
