import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../services/emby_connection_service.dart';

/// Translate connection errors without exposing raw URLs, credentials or bodies.
String describeEmbyConnectionError(S l, Object error) {
  if (error is! EmbyConnectionException) return l.embyConnectUnexpected;
  switch (error.code) {
    case 'invalid_url':
      return l.embyConnectInvalidUrl;
    case 'invalid_credentials':
      return l.embyConnectInvalidCredentials;
    case 'forbidden':
      return l.embyConnectForbidden;
    case 'timeout':
      return l.embyConnectTimeout;
    case 'network':
      return l.embyConnectNetwork;
    case 'tls':
      return l.embyConnectTls;
    case 'bad_response':
      return l.embyConnectBadResponse;
    case 'not_found':
      return l.embyConnectNotFound;
    case 'server_error':
      return l.embyConnectServerError(error.statusCode ?? 500);
    case 'http':
      return l.embyConnectHttpError(error.statusCode ?? 0);
    default:
      return l.embyConnectUnexpected;
  }
}

/// Persistent state for opening a saved media source, including embedded routes.
/// Users can always leave while a request is pending; errors remain until retry.
class EmbyConnectionStatus extends StatelessWidget {
  const EmbyConnectionStatus({
    super.key,
    required this.serverName,
    required this.serverUrl,
    required this.connecting,
    required this.onBack,
    required this.onRetry,
    this.loadingLibrary = false,
    this.error,
  });

  final String serverName;
  final String serverUrl;
  final bool connecting;
  final bool loadingLibrary;
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final uri = Uri.tryParse(serverUrl);
    // Show the source address without query/userinfo, even for old saved URLs.
    final displayUrl = uri != null && uri.host.isNotEmpty
        ? uri.replace(userInfo: '', query: '', fragment: '').toString()
        : '';
    return ColoredBox(
      color: scheme.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Semantics(
              liveRegion: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (connecting)
                    const SizedBox(
                      key: ValueKey('emby-connecting-spinner'),
                      height: 32,
                      width: 32,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  else
                    Icon(Icons.cloud_off_outlined,
                        size: 44, color: scheme.error),
                  const SizedBox(height: 20),
                  Text(
                    connecting
                        ? (loadingLibrary
                            ? l.embyConnectLoadingLibrary
                            : l.embyConnectConnecting(serverName))
                        : l.embyConnectFailedTitle(serverName),
                    key: const ValueKey('emby-connection-title'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (displayUrl.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(displayUrl,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    connecting
                        ? l.embyConnectWaitingHint
                        : (error ?? l.embyConnectUnexpected),
                    key: const ValueKey('emby-connection-detail'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color:
                          connecting ? scheme.onSurfaceVariant : scheme.error,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: DesignSystem.space3,
                    runSpacing: DesignSystem.space2,
                    children: [
                      OutlinedButton.icon(
                        key: const ValueKey('emby-connection-back'),
                        onPressed: onBack,
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: Text(l.embyBackToLibrary),
                      ),
                      if (!connecting)
                        FilledButton.icon(
                          key: const ValueKey('emby-connection-retry'),
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: Text(l.retry),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
