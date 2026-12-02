import 'package:flutter/material.dart';

/// Where an action is shown on a project/server row.
enum SiteActionPlace {
  /// Small icon button in the collapsed row.
  header,

  /// Labelled button in the expanded details.
  details,
}

/// One allowlisted action on a project or server-only row.
class SiteRowAction {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final SiteActionPlace place;

  /// Uses a filled style for the main action of a group.
  final bool filled;

  /// Uses the strongest call-to-action style, for "Deploy to this server".
  final bool prominent;

  /// Uses the error colour for destructive actions.
  final bool danger;

  /// Labelled actions with the same menu name share one dropdown button in the
  /// expanded details (e.g. the four server logs); null shows a button.
  final String? menu;

  const SiteRowAction(
    this.icon,
    this.label,
    this.onPressed, {
    this.place = SiteActionPlace.header,
    this.filled = false,
    this.prominent = false,
    this.danger = false,
    this.menu,
  });

  String get tooltip => label;
}

/// The buttons of a row. [compact] shows only icons, for the collapsed header.
class SiteActionBar extends StatelessWidget {
  final List<SiteRowAction> actions;
  final bool compact;

  const SiteActionBar({
    super.key,
    required this.actions,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();

    if (compact) {
      return Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [for (final action in actions) _button(context, action)],
      );
    }

    // Labelled: the main and everyday actions first, actions that share a menu
    // as one dropdown where the first of them is, and destructive ones apart.
    final main = <Widget>[];
    final menus = <String, List<SiteRowAction>>{};
    for (final action in actions.where((action) => !action.danger)) {
      final menu = action.menu;
      if (menu == null) {
        main.add(_button(context, action));
      } else if (!menus.containsKey(menu)) {
        menus[menu] = [action];
        main.add(Builder(
            builder: (context) => _menuButton(context, menu, menus[menu]!)));
      } else {
        menus[menu]!.add(action);
      }
    }
    final danger = [
      for (final action in actions.where((action) => action.danger))
        _button(context, action)
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final mainWrap = Wrap(spacing: 6, runSpacing: 6, children: main);
      final dangerWrap = Wrap(spacing: 6, runSpacing: 6, children: danger);
      if (danger.isEmpty) return mainWrap;
      if (main.isEmpty) return dangerWrap;
      if (constraints.maxWidth < 640) {
        return Wrap(spacing: 6, runSpacing: 6, children: [...main, ...danger]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: mainWrap),
          const SizedBox(width: 12),
          dangerWrap,
        ],
      );
    });
  }

  /// One button that opens the actions sharing [menu].
  Widget _menuButton(
      BuildContext context, String menu, List<SiteRowAction> items) {
    return MenuAnchor(
      menuChildren: [
        for (final item in items)
          MenuItemButton(
            leadingIcon: Icon(item.icon, size: 18),
            onPressed: item.onPressed,
            child: Text(item.label),
          ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: menu,
        child: OutlinedButton.icon(
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10, vertical: 2)),
          ),
          icon: Icon(items.first.icon, size: 17),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text(menu), const Icon(Icons.arrow_drop_down, size: 18)],
          ),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, SiteRowAction action) {
    final colors = Theme.of(context).colorScheme;
    final foreground = action.danger
        ? colors.error
        : action.filled || action.prominent
            ? colors.primary
            : null;

    if (compact) {
      return Tooltip(
        message: action.tooltip,
        child: IconButton(
          icon: Icon(action.icon, size: 17, color: foreground),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          onPressed: action.onPressed,
        ),
      );
    }

    final label = Text(action.label);
    final style = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: WidgetStatePropertyAll(
          const EdgeInsets.symmetric(horizontal: 10, vertical: 2)),
    );

    final button = switch ((action.danger, action.prominent, action.filled)) {
      (true, _, _) => OutlinedButton.icon(
          style: style,
          icon: Icon(action.icon, size: 17, color: colors.error),
          label: label,
          onPressed: action.onPressed,
        ),
      (_, true, _) => FilledButton.icon(
          style: style,
          icon: Icon(action.icon, size: 17),
          label: label,
          onPressed: action.onPressed,
        ),
      (_, _, true) => FilledButton.tonalIcon(
          style: style,
          icon: Icon(action.icon, size: 17),
          label: label,
          onPressed: action.onPressed,
        ),
      _ => OutlinedButton.icon(
          style: style,
          icon: Icon(action.icon, size: 17),
          label: label,
          onPressed: action.onPressed,
        ),
    };
    return Tooltip(message: action.tooltip, child: button);
  }
}
