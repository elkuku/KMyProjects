import 'package:flutter/material.dart';

/// A status line that sums up a list ("3 problems", "URGENT: 1 security update") and opens the
/// list below it on a click. It starts collapsed; without [children] it is a plain status line.
class CollapsibleStatus extends StatefulWidget {
  /// Green check when true, the error colour and icon when false.
  final bool ok;

  /// The summing-up header.
  final String label;

  /// Optional muted text after [label], such as a short preview of the list.
  final String detail;

  final List<Widget> children;

  const CollapsibleStatus({
    super.key,
    required this.ok,
    required this.label,
    this.detail = '',
    this.children = const [],
  });

  @override
  State<CollapsibleStatus> createState() => _CollapsibleStatusState();
}

class _CollapsibleStatusState extends State<CollapsibleStatus> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final color = widget.ok
        ? (dark ? Colors.green.shade300 : Colors.green.shade800)
        : colors.error;
    final canExpand = widget.children.isNotEmpty;

    final header = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 8),
            child: Icon(
              widget.ok ? Icons.check_circle_outline : Icons.error_outline,
              size: 17,
              color: color,
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: widget.label,
                  style: TextStyle(
                    color: widget.ok ? null : color,
                    fontWeight: widget.ok ? null : FontWeight.w600,
                  ),
                ),
                if (widget.detail.isNotEmpty && !expanded)
                  TextSpan(
                    text: '  ${widget.detail}',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
              ]),
              maxLines: expanded ? null : 1,
              overflow: expanded ? null : TextOverflow.ellipsis,
            ),
          ),
          if (canExpand)
            Icon(expanded ? Icons.expand_less : Icons.expand_more,
                size: 20, color: colors.onSurfaceVariant),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canExpand)
          InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => setState(() => expanded = !expanded),
            child: Tooltip(
              message: expanded ? 'Hide the list' : 'Show the list',
              waitDuration: const Duration(milliseconds: 500),
              child: header,
            ),
          )
        else
          header,
        if (expanded)
          Padding(
            padding: const EdgeInsets.only(left: 25, top: 2, bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: widget.children,
            ),
          ),
      ],
    );
  }
}
