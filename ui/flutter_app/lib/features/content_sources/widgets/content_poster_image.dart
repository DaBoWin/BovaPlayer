import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/aes_cbc_pure.dart';

class ContentPosterImage extends StatefulWidget {
  const ContentPosterImage({
    super.key,
    required this.url,
    this.decode,
    this.headers,
    this.fit = BoxFit.cover,
    this.placeholderIconSize = 28,
  });

  final String? url;
  final Map<String, dynamic>? decode;
  final Map<String, String>? headers;
  final BoxFit fit;
  final double placeholderIconSize;

  static final Map<String, Future<Uint8List?>> _decodeCache = {};

  static Future<Uint8List?> fetchAndDecryptImage({
    required String url,
    required Map<String, dynamic> decode,
    Map<String, String>? headers,
    http.Client? client,
  }) async {
    final keyHex = decode['key']?.toString() ?? '';
    final ivHex = decode['iv']?.toString() ?? '';
    final keyBytes = AesCbcPure.bytesFromHex(keyHex);
    final ivBytes = AesCbcPure.bytesFromHex(ivHex);
    if (keyBytes == null || ivBytes == null) return null;

    final httpClient = client ?? http.Client();
    try {
      final resp = await httpClient
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final pad = (decode['padding']?.toString() ?? 'pkcs7').toLowerCase();
      return AesCbcPure.decrypt(
        cipherBytes: resp.bodyBytes,
        key: keyBytes,
        iv: ivBytes,
        noPadding: pad == 'none' || pad == 'nopadding',
      );
    } catch (_) {
      return null;
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  @override
  State<ContentPosterImage> createState() => _ContentPosterImageState();
}

class _ContentPosterImageState extends State<ContentPosterImage> {
  Future<Uint8List?>? _decodeFuture;

  @override
  void initState() {
    super.initState();
    _initDecode();
  }

  @override
  void didUpdateWidget(covariant ContentPosterImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.decode != widget.decode) {
      _initDecode();
    }
  }

  void _initDecode() {
    final url = widget.url;
    final decode = widget.decode;
    if (url == null || !url.startsWith('http') || decode == null) {
      _decodeFuture = null;
      return;
    }
    final key = '$url|${decode['key']}|${decode['iv']}';
    _decodeFuture = ContentPosterImage._decodeCache.putIfAbsent(
      key,
      () => ContentPosterImage.fetchAndDecryptImage(
        url: url,
        decode: decode,
        headers: widget.headers,
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Icons.movie_outlined,
        size: widget.placeholderIconSize,
        color: scheme.onSurface.withValues(alpha: 0.32),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    if (url == null || !url.startsWith('http')) {
      return _placeholder(context);
    }

    if (widget.decode != null && _decodeFuture != null) {
      return FutureBuilder<Uint8List?>(
        future: _decodeFuture,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes != null && bytes.isNotEmpty) {
            return Image.memory(
              bytes,
              fit: widget.fit,
              errorBuilder: (_, __, ___) => _placeholder(context),
            );
          }
          return _placeholder(context);
        },
      );
    }

    return Image.network(
      url,
      fit: widget.fit,
      headers: (widget.headers == null || widget.headers!.isEmpty)
          ? null
          : widget.headers,
      errorBuilder: (_, __, ___) => _placeholder(context),
    );
  }
}
