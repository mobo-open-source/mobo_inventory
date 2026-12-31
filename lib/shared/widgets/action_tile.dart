import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hugeicons/hugeicons.dart';

/// List tile for an action on the profile or settings screens.
///
/// [destructive] draws the icon and title in [destructiveColor], for actions
/// such as logging out. [trailing] replaces the default chevron.
class ActionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;

  const ActionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
    this.trailing,
    this.destructive = false,
  });

  /// Red used for the icon and title of a [destructive] tile.
  static const Color destructiveColor = Color(0xFFD32F2F);

  /// SVG paths of the current hugeicons Logout01 icon.
  ///
  /// The hugeicons font this app bundles has an older glyph for it.
  static const String _logoutPaths =
      '<path d="M15.5 8.04045C15.4588 6.87972 15.3216 6.15451 14.8645 5.58671C14.2114 4.77536 13.0944 4.52064 10.8605 4.01121L9.85915 3.78286C6.4649 3.00882 4.76777 2.6218 3.63388 3.51317C2.5 4.40454 2.5 6.1257 2.5 9.56803V14.432C2.5 17.8743 2.5 19.5955 3.63388 20.4868C4.76777 21.3782 6.4649 20.9912 9.85915 20.2171L10.8605 19.9888C13.0944 19.4794 14.2114 19.2246 14.8645 18.4133C15.3216 17.8455 15.4588 17.1203 15.5 15.9595"/>'
      '<path d="M18.5 9.01172C18.5 9.01172 21.5 11.2212 21.5 12.0117C21.5 12.8023 18.5 15.0117 18.5 15.0117M21 12.0117H8.49998"/>';

  /// Draws [icon], using [_logoutPaths] in place of the font's logout glyph.
  Widget _leading(Color color) {
    if (icon != HugeIcons.strokeRoundedLogout01) {
      return Icon(icon, color: color);
    }
    return SvgPicture.string(
      '<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" '
      'stroke="#000" stroke-width="1.5" stroke-linecap="round" '
      'stroke-linejoin="round">$_logoutPaths</svg>',
      width: 24,
      height: 24,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color titleColor = destructive
        ? destructiveColor
        : (isDark ? Colors.white : Colors.black87);
    final Color iconColor = destructive
        ? destructiveColor
        : (isDark ? Colors.grey[400]! : Colors.grey[600]!);

    return ListTile(
      leading: _leading(iconColor),
      title: Text(
        title,
        style: TextStyle(
          color: titleColor,
          fontWeight: destructive ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 13,
          color: isDark ? Colors.grey[400] : Colors.grey[600],
        ),
      ),
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    );
  }
}
