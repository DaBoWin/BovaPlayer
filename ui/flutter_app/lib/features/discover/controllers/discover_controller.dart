import 'package:flutter/foundation.dart';

import '../models/discover_feed.dart';
import '../models/discover_section.dart';
import '../services/tmdb_service.dart';

class DiscoverController extends ChangeNotifier {
  DiscoverController({TmdbService? service})
      : _service = service ?? TmdbService();

  final TmdbService _service;

  bool _isLoading = false;
  String? _errorMessage;
  DiscoverPayload? _payload;
  DiscoverFeed _currentFeed = DiscoverFeed.home;
  int _loadGeneration = 0;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  DiscoverPayload? get payload => _payload;
  DiscoverFeed get currentFeed => _currentFeed;
  bool get isConfigured => _service.isConfigured;

  String imageUrl(String? path, {String size = 'w780'}) {
    return _service.imageUrl(path, size: size);
  }

  Future<void> load(DiscoverFeed feed, {bool force = false}) async {
    if (_isLoading && !force) return;
    if (!force && _payload != null && _currentFeed == feed) return;

    final generation = ++_loadGeneration;
    _isLoading = true;
    _errorMessage = null;
    _currentFeed = feed;
    notifyListeners();

    try {
      final result = await _service.fetchPayload(feed);
      if (generation != _loadGeneration) return;
      _payload = result;
    } catch (error) {
      if (generation != _loadGeneration) return;
      _errorMessage = error.toString();
    } finally {
      if (generation == _loadGeneration) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    super.dispose();
  }

  Future<void> refresh() {
    return load(_currentFeed, force: true);
  }
}
