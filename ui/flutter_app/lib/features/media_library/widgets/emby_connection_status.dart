import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_button.dart';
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.cardTheme.color ?? scheme.surfaceContainerHighest;
    final statusAccent = connecting ? scheme.primary : scheme.error;
    final uri = Uri.tryParse(serverUrl);
    // Show the source address without query/userinfo, even for old saved URLs.
    final displayUrl = uri != null && uri.host.isNotEmpty
        ? uri.replace(userInfo: '', query: '', fragment: '').toString()
        : '';

    return ColoredBox(
      color: scheme.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(DesignSystem.space5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(
                    alpha: isDark ? 0.55 : 0.7,
                  ),
                  width: 0.5,
                ),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.045),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
              ),
              child: Semantics(
                liveRegion: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusAccent.withValues(
                          alpha: isDark ? 0.16 : 0.10,
                        ),
                        border: Border.all(
                          color: statusAccent.withValues(
                            alpha: isDark ? 0.34 : 0.22,
                          ),
                          width: 1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: connecting
                          ? SizedBox(
                              key: const ValueKey('emby-connecting-spinner'),
                              height: 32,
                              width: 32,
                              child: Center(
                                child: CupertinoActivityIndicator(
                                  radius: 13,
                                  color: scheme.primary,
                                ),
                              ),
                            )
                          : Icon(
                              CupertinoIcons.wifi_exclamationmark,
                              size: 28,
                              color: scheme.error,
                            ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      connecting
                          ? (loadingLibrary
                              ? l.embyConnectLoadingLibrary
                              : l.embyConnectConnecting(serverName))
                          : l.embyConnectFailedTitle(serverName),
                      key: const ValueKey('emby-connection-title'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: DesignSystem.weightSemibold,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (displayUrl.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _EndpointStatusChip(
                        url: displayUrl,
                        accent: statusAccent,
                        isDark: isDark,
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (connecting)
                      Text(
                        l.embyConnectWaitingHint,
                        key: const ValueKey('emby-connection-detail'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.error.withValues(
                            alpha: isDark ? 0.14 : 0.08,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.error.withValues(
                              alpha: isDark ? 0.34 : 0.22,
                            ),
                            width: 0.5,
                          ),
                        ),
                        child: Text(
                          error ?? l.embyConnectUnexpected,
                          key: const ValueKey('emby-connection-detail'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurface,
                            height: 1.5,
                          ),
                        ),
                      ),
                    const SizedBox(height: 22),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: DesignSystem.space3,
                      runSpacing: DesignSystem.space2,
                      children: [
                        BovaButton(
                          key: const ValueKey('emby-connection-back'),
                          text: l.embyBackToLibrary,
                          icon: CupertinoIcons.chevron_back,
                          style: BovaButtonStyle.secondary,
                          onPressed: onBack,
                        ),
                        if (!connecting)
                          BovaButton(
                            key: const ValueKey('emby-connection-retry'),
                            text: l.retry,
                            icon: CupertinoIcons.refresh,
                            style: BovaButtonStyle.primary,
                            onPressed: onRetry,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EndpointStatusChip extends StatelessWidget {
  const _EndpointStatusChip({
    required this.url,
    required this.accent,
    required this.isDark,
  });

  final String url;
  final Color accent;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.30 : 0.22),
          width: 0.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DesignSystem.textXs,
                fontWeight: DesignSystem.weightMedium,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
