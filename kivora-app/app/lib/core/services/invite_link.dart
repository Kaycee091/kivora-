import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import 'storage_service.dart';

/// Invite links and the code someone arrived with.
///
/// A link only carries the branch code. Opening it never adds anyone to a
/// branch: the person still signs in (or signs up), the code is checked by the
/// server, they fill in the branch's form and an admin approves them.
class InviteLink {
  InviteLink._();

  /// Optional public address for invite links (for example a site that opens
  /// the app), set at build time: --dart-define=INVITE_BASE_URL=https://…
  static const _baseUrl = String.fromEnvironment('INVITE_BASE_URL');

  static const _storageKey = 'kivora.pending_invite_code';
  static String? _pending;

  /// Codes are letters, digits and dashes.
  static String? clean(String? code) {
    final c = (code ?? '').trim().toUpperCase();
    return RegExp(r'^[A-Z0-9-]{3,40}$').hasMatch(c) ? c : null;
  }

  /// The link to put in an invitation: opens the Kivora app on Android and iOS.
  static Uri appLink(String code) => Uri(scheme: 'kivora', host: 'app', path: '/join', queryParameters: {'code': code});

  /// A link that also works in a browser, when one is available: the web app
  /// itself, or the address set with INVITE_BASE_URL.
  static Uri? webLink(String code) {
    if (_baseUrl.isNotEmpty) {
      final base = Uri.parse(_baseUrl);
      return base.replace(path: '${base.path.replaceAll(RegExp(r'/$'), '')}/join', queryParameters: {'code': code});
    }
    if (kIsWeb) {
      final b = Uri.base;
      return Uri.parse('${b.origin}${b.path}#/join?code=${Uri.encodeQueryComponent(code)}');
    }
    return null;
  }

  /// The invitation text that is shared.
  static String message(String code, {String? branchName}) {
    final web = webLink(code);
    final where = (branchName ?? '').trim().isEmpty ? 'our branch' : branchName!.trim();
    return [
      'You are invited to join $where on Kivora.',
      '',
      'Open this link on your phone with Kivora installed:',
      appLink(code).toString(),
      if (web != null) ...['', 'Or in a browser:', web.toString()],
      '',
      'Or open Kivora, choose "Join an Existing Branch" and enter the code: $code',
    ].join('\n');
  }

  /// Opens the phone's share sheet with the invitation.
  static Future<void> share(BuildContext context, String code, {String? branchName}) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      text: message(code, branchName: branchName),
      subject: 'Join ${(branchName ?? '').trim().isEmpty ? 'my branch' : branchName!.trim()} on Kivora',
      // iPad needs to know where the sheet comes from.
      sharePositionOrigin: box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null,
    ));
  }

  // ── The code from a link, kept through sign-up / sign-in ──

  static String? get pendingCode => _pending;

  static Future<void> remember(String code) async {
    final c = clean(code);
    if (c == null) return;
    _pending = c;
    await StorageService().setString(_storageKey, c);
  }

  /// Reads a code saved before the app was closed (for example while the
  /// person was confirming their email).
  static Future<void> restore() async {
    _pending ??= clean(await StorageService().getString(_storageKey));
  }

  /// Returns the pending code and forgets it.
  static String? take() {
    final c = _pending;
    _pending = null;
    if (c != null) StorageService().remove(_storageKey);
    return c;
  }

  @visibleForTesting
  static void resetForTests() => _pending = null;
}
