import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../../core/theme/app_theme.dart';

/// Grouped kanban view, as in Odoo: one column per group, side by side and
/// scrolled horizontally.
///
/// A column's header shows its record count on the server, not just the cards
/// loaded so far. Each column scrolls on its own, loads its records the first
/// time it is built, and offers "Load more" while it shows fewer cards than its
/// count. Pulling down at the top of any column calls [onRefresh].
class MoboKanbanBoard<T> extends StatelessWidget {
  const MoboKanbanBoard({
    super.key,
    required this.groups,
    required this.loadedGroups,
    required this.onLoadGroup,
    required this.itemBuilder,
    this.onLoadMore,
    this.onRefresh,
    this.bottomPadding = 16,
  });

  /// Group label → record count, in the order to show the columns.
  final Map<String, int> groups;

  /// Group label → the records loaded for it; absent until loaded.
  final Map<String, List<T>> loadedGroups;

  /// Loads a group's first records, which must then arrive in [loadedGroups].
  ///
  /// The column shows Retry when the call ends without them, so this should
  /// handle its own errors rather than throw.
  final Future<void> Function(String groupKey) onLoadGroup;

  /// Appends a group's next records; null leaves out "Load more".
  final Future<void> Function(String groupKey)? onLoadMore;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Future<void> Function()? onRefresh;

  /// Room under each column's last card (e.g. to clear a FAB).
  final double bottomPadding;

  /// Width of each column.
  static const double columnWidth = 304;

  @override
  Widget build(BuildContext context) {
    final keys = groups.keys.toList();
    final board = ListView.separated(
      key: const ValueKey('kanbanBoard'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      itemCount: keys.length,
      separatorBuilder: (_, __) => const SizedBox(width: 12),
      itemBuilder: (context, index) {
        final key = keys[index];
        return SizedBox(
          width: columnWidth,
          child: _KanbanColumn<T>(
            key: ValueKey('kanbanColumn_$key'),
            groupKey: key,
            count: groups[key] ?? 0,
            items: loadedGroups[key],
            onLoad: onLoadGroup,
            onLoadMore: onLoadMore,
            itemBuilder: itemBuilder,
            bottomPadding: bottomPadding,
          ),
        );
      },
    );

    if (onRefresh == null) return board;
    return RefreshIndicator(
      onRefresh: onRefresh!,
      color: Theme.of(context).primaryColor,
      // Only the columns' vertical lists count; the board itself scrolls
      // sideways.
      notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
      child: board,
    );
  }
}

/// One column of the board: its header, cards, and loading and retry states.
class _KanbanColumn<T> extends StatefulWidget {
  const _KanbanColumn({
    super.key,
    required this.groupKey,
    required this.count,
    required this.items,
    required this.onLoad,
    required this.onLoadMore,
    required this.itemBuilder,
    required this.bottomPadding,
  });

  final String groupKey;
  final int count;
  final List<T>? items;
  final Future<void> Function(String groupKey) onLoad;
  final Future<void> Function(String groupKey)? onLoadMore;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final double bottomPadding;

  @override
  State<_KanbanColumn<T>> createState() => _KanbanColumnState<T>();
}

/// Loads the column's records on first build, and again after they are cleared.
class _KanbanColumnState<T> extends State<_KanbanColumn<T>> {
  bool _loading = false;
  bool _loadingMore = false;

  /// Set once this column has asked for its records, so a failed load is not
  /// retried on every rebuild.
  ///
  /// Cleared when the records arrive or go away again, for example after the
  /// filters change.
  bool _requested = false;

  /// True when a load finished without records arriving; the column offers
  /// Retry.
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _ensureLoaded();
  }

  @override
  void didUpdateWidget(covariant _KanbanColumn<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items != null) {
      _requested = false;
      _failed = false;
    } else if (oldWidget.items != null) {
      _requested = false;
      _failed = false;
      _ensureLoaded();
    }
  }

  void _ensureLoaded() {
    if (widget.items != null || _requested) return;
    _requested = true;
    // Loading notifies the provider, which can't happen during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted || _loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      await widget.onLoad(widget.groupKey);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = widget.items == null;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || widget.onLoadMore == null) return;
    setState(() => _loadingMore = true);
    try {
      await widget.onLoadMore!(widget.groupKey);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark ? Colors.grey[850]! : Colors.white;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          Expanded(child: _buildBody(isDark)),
        ],
      ),
    );
  }

  /// The group's name and record count in a black pill, such as "Clothes (77)".
  ///
  /// A long name is ellipsized; the count never is.
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.groupKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pillStyle,
                ),
              ),
              const SizedBox(width: 6),
              Text('(${widget.count})', style: _pillStyle),
            ],
          ),
        ),
      ),
    );
  }

  static const TextStyle _pillStyle = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: Colors.white,
  );

  Widget _buildBody(bool isDark) {
    final items = widget.items;
    final padding = EdgeInsets.fromLTRB(10, 0, 10, widget.bottomPadding);

    if (items == null) {
      if (!_failed) return _ColumnShimmer(padding: padding);
      return ListView(
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: [
          const SizedBox(height: 16),
          Center(
            child: TextButton(onPressed: _load, child: const Text('Retry')),
          ),
        ],
      );
    }

    final hasMore = widget.onLoadMore != null && items.length < widget.count;
    return ListView.builder(
      // Sharing the screen's primary scroll controller would tie all the
      // columns together.
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      itemCount: items.isEmpty ? 1 : items.length + (hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No records',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
            ),
          );
        }
        if (index == items.length) return _buildLoadMore(items.length);
        return widget.itemBuilder(context, items[index]);
      },
    );
  }

  Widget _buildLoadMore(int shown) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Center(
        child: TextButton(
          onPressed: _loadingMore ? null : _loadMore,
          child: _loadingMore
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text('Load more (${widget.count - shown})'),
        ),
      ),
    );
  }
}

/// Placeholder cards shown while a column loads its first records.
class _ColumnShimmer extends StatelessWidget {
  const _ColumnShimmer({required this.padding});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Shimmer.fromColors(
      baseColor: AppTheme.shimmerBase(isDark),
      highlightColor: AppTheme.shimmerHighlight(isDark),
      child: ListView(
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              height: 88,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
            ),
        ],
      ),
    );
  }
}
