import 'package:flutter/foundation.dart';

import '../utils/phone_number.dart';
import 'url_launcher_client.dart';

/// How a [WhatsAppLauncher.open] attempt resolved.
enum WhatsAppLaunchOutcome {
  /// The native WhatsApp app URI was launched successfully.
  launchedNative,

  /// The native URI failed (returned `false` or threw), but the
  /// `https://wa.me/` web fallback launched successfully.
  launchedWeb,

  /// Both the native URI and the web fallback failed or threw.
  failed,

  /// The region had no usable WhatsApp number, so no launch was attempted.
  unavailable,
}

class WhatsAppLaunchResult {
  const WhatsAppLaunchResult(this.outcome, {this.normalizedNumber});

  final WhatsAppLaunchOutcome outcome;
  final String? normalizedNumber;

  bool get succeeded =>
      outcome == WhatsAppLaunchOutcome.launchedNative ||
      outcome == WhatsAppLaunchOutcome.launchedWeb;
}

/// Opens a WhatsApp chat for a given phone number, preferring the native
/// app and falling back to the WhatsApp web link when the native app
/// can't be opened (not installed, launch returns `false`, or throws).
class WhatsAppLauncher {
  const WhatsAppLauncher({
    UrlLauncherClient client = const UrlLauncherClientImpl(),
  }) : _client = client;

  final UrlLauncherClient _client;

  /// Normalizes [rawNumber] and attempts to open a WhatsApp chat with it,
  /// trying the native `whatsapp://` URI first and the `https://wa.me/`
  /// web URI only if the native attempt fails or throws.
  ///
  /// [dialCode] (e.g. `+963`) supplies the country code for a number
  /// written locally, which is how most verified regional contact numbers
  /// are stored. An already-international [rawNumber] keeps its own country
  /// code regardless, and without [dialCode] a local number still resolves
  /// to [WhatsAppLaunchOutcome.unavailable] rather than a guessed country.
  ///
  /// A non-empty [text] is prefilled as the chat's message, for the user to
  /// review and send themselves.
  Future<WhatsAppLaunchResult> open(
    String? rawNumber, {
    String? dialCode,
    String? text,
  }) async {
    final normalized = dialCode == null
        ? normalizeWhatsAppNumber(rawNumber)
        : normalizeWhatsAppNumberWithDialCode(rawNumber, dialCode);
    if (normalized == null) {
      return const WhatsAppLaunchResult(WhatsAppLaunchOutcome.unavailable);
    }

    // Spaces as %20, not '+', which WhatsApp would show literally.
    final message = text == null || text.trim().isEmpty
        ? ''
        : '&text=${Uri.encodeComponent(text)}';
    final nativeUri = Uri.parse('whatsapp://send?phone=$normalized$message');
    try {
      if (await _client.launch(nativeUri)) {
        return WhatsAppLaunchResult(
          WhatsAppLaunchOutcome.launchedNative,
          normalizedNumber: normalized,
        );
      }
    } catch (error) {
      debugPrint('WhatsApp native launch failed, trying web fallback: $error');
    }

    final webUri = Uri.parse(
      message.isEmpty
          ? 'https://wa.me/$normalized'
          : 'https://wa.me/$normalized?${message.substring(1)}',
    );
    try {
      if (await _client.launch(webUri)) {
        return WhatsAppLaunchResult(
          WhatsAppLaunchOutcome.launchedWeb,
          normalizedNumber: normalized,
        );
      }
    } catch (error) {
      debugPrint('WhatsApp web fallback launch failed: $error');
    }

    return WhatsAppLaunchResult(
      WhatsAppLaunchOutcome.failed,
      normalizedNumber: normalized,
    );
  }
}
