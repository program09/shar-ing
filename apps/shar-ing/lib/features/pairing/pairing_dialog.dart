import 'package:material_ui/material_ui.dart';

import '../../core/bridge/engine_models.dart';
import '../../core/l10n/app_strings.dart';

class PairingDialog extends StatelessWidget {
  const PairingDialog({
    super.key,
    required this.prompt,
    required this.onAccept,
    required this.onReject,
  });

  final PendingPairingPrompt prompt;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final code = prompt.verificationCode;
    final formattedCode = code.length == 6
        ? '${code.substring(0, 3)} ${code.substring(3)}'
        : code;

    return AlertDialog(
      icon: const Icon(Icons.verified_user_outlined, size: 36),
      title: Text(
        prompt.isIncoming ? s.pairingRequestTitle : s.pairingDeviceTitle,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            prompt.isIncoming
                ? s.pairingIncomingBody(prompt.peerDeviceName)
                : s.pairingOutgoingBody(prompt.peerDeviceName),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              formattedCode,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            s.pairingEncryptedHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
      actions: prompt.isIncoming
          ? [
              TextButton(
                onPressed: onReject,
                child: Text(s.reject),
              ),
              FilledButton.icon(
                onPressed: onAccept,
                icon: const Icon(Icons.check),
                label: Text(s.confirm),
              ),
            ]
          : [
              TextButton(
                onPressed: onReject,
                child: Text(s.close),
              ),
            ],
    );
  }
}
