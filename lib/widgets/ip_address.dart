import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import '../support/server_health.dart';

/// Opens a link; tests replace it.
typedef OpenLink = Future<bool> Function(Uri uri);

/// Public pages about an IP, opened in the browser only on a click.
List<({String name, Uri uri})> ipInfoLinks(String ip) => [
      (name: 'ipinfo.io', uri: Uri.https('ipinfo.io', '/$ip')),
      (name: 'AbuseIPDB', uri: Uri.https('www.abuseipdb.com', '/check/$ip')),
      (name: 'Shodan', uri: Uri.https('www.shodan.io', '/host/$ip')),
    ];

/// "DE" → 🇩🇪 (two regional indicator letters); empty for anything that is not a 2-letter code.
String countryFlag(String code) {
  final upper = code.toUpperCase();
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(upper)) return '';
  return String.fromCharCodes(upper.codeUnits.map((c) => 0x1F1E6 + c - 0x41));
}

/// An IP from a server-health report: its country flag, the address, and either a "your IP"
/// tag (the app's own address) or a menu of public pages about it.
class IpAddress extends StatelessWidget {
  final String ip;
  final SecurityHealth security;
  final TextStyle? style;
  final OpenLink openLink;

  const IpAddress({
    super.key,
    required this.ip,
    required this.security,
    this.style,
    this.openLink = launchUrl,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final code = security.countries[ip] ?? '';
    final flag = countryFlag(code);
    final textStyle = style ?? monoTextStyle;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: code.isEmpty ? 'Country unknown' : code,
          child: SizedBox(
            width: 24,
            child: Text(flag.isEmpty ? '·' : flag,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: (textStyle.fontSize ?? 14) + 1,
                    color: flag.isEmpty ? colors.onSurfaceVariant : null)),
          ),
        ),
        const SizedBox(width: 4),
        SelectableText(ip, style: textStyle),
        const SizedBox(width: 4),
        if (security.isViewer(ip))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text('your IP',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.onPrimaryContainer)),
          )
        else
          PopupMenuButton<Uri>(
            tooltip: 'Look up $ip',
            padding: EdgeInsets.zero,
            iconSize: 16,
            constraints: const BoxConstraints(),
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(24, 24)),
              padding: WidgetStatePropertyAll(EdgeInsets.all(2)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: Icon(Icons.open_in_new, color: colors.onSurfaceVariant),
            onSelected: openLink,
            itemBuilder: (_) => [
              for (final link in ipInfoLinks(ip))
                PopupMenuItem(value: link.uri, child: Text(link.name)),
            ],
          ),
      ],
    );
  }
}
