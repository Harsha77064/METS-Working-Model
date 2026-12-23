import '../data/repository.dart';
import '../models/visit.dart';
import 'resource.dart';

/// The employee's visits, shared by Home, Visits and Visit detail, so a
/// saved visit shows up on all of them at once.
class VisitStore {
  VisitStore._();

  /// The single shared instance ("singleton"): use VisitStore.instance.
  static final instance = VisitStore._();

  final visits = Resource<List<Visit>>(() => Repository.instance.getVisits());

  Visit? byId(String id) {
    if (!visits.hasData) return null;
    for (final v in visits.data) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// Sends the visit to the server, then puts the server's copy in the list:
  /// on top when it is new, in its old place when it was edited.
  /// Throws an ApiException if it can't be saved.
  Future<Visit> save(VisitInput input) async {
    final saved = await Repository.instance.saveVisit(input);
    final current = visits.hasData ? visits.data : <Visit>[];
    final exists = current.any((v) => v.id == saved.id);
    // A NEW list on purpose, so the screens notice the change.
    visits.set([
      if (!exists) saved,
      for (final v in current) v.id == saved.id ? saved : v,
    ]);
    return saved;
  }

  void clear() => visits.clear();
}
