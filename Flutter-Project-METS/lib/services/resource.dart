import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';

/// Data that comes from the server. At any moment it is loading, has
/// arrived ([data]), or failed ([error]). Screens show it with ResourceView.
///
/// It is a ChangeNotifier: it tells every listening widget when it changes.
class Resource<T> extends ChangeNotifier {
  Resource(this._fetch);

  /// How to get the data, e.g. () => Repository.instance.getVisits()
  final Future<T> Function() _fetch;

  T? _data;
  bool _hasData = false;
  String? _error;
  Future<void>? _loading;
  int _generation = 0; // changes on clear(), so late answers are ignored

  bool get hasData => _hasData;
  bool get isLoading => _loading != null;
  String? get error => _error; // the last load's error message, if it failed

  /// Only use when [hasData] is true.
  T get data => _data as T;

  /// Fetches the data. Old data stays on screen while new data loads.
  Future<void> load() {
    final running = _loading;
    if (running != null) return running; // already loading: wait for it
    _error = null;
    final future = _loading = _run();
    notifyListeners();
    return future;
  }

  Future<void> _run() async {
    final generation = _generation;
    try {
      final value = await _fetch();
      if (generation != _generation) return;
      _data = value;
      _hasData = true;
    } catch (e) {
      if (generation != _generation) return;
      _error = errorMessage(e);
    } finally {
      if (generation == _generation) {
        _loading = null;
        notifyListeners();
      }
    }
  }

  /// Replaces the data, e.g. with the visit list after a save.
  void set(T value) {
    _data = value;
    _hasData = true;
    _error = null;
    notifyListeners();
  }

  /// Forgets everything, e.g. on log out.
  void clear() {
    _generation++;
    _data = null;
    _hasData = false;
    _error = null;
    _loading = null;
    notifyListeners();
  }
}
