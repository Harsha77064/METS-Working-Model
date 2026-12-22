import 'package:material_ui/material_ui.dart';

import '../models/visit.dart';
import '../services/visit_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/pills.dart';
import '../widgets/resource_view.dart';
import '../widgets/status_chip.dart';
import 'new_visit_screen.dart';
import 'visit_detail_screen.dart';

/// Visits tab (PDF page 4): filter chips + list of visit cards + "New visit".
///
/// StatefulWidget because it remembers which filter chip is selected.
class VisitsScreen extends StatefulWidget {
  const VisitsScreen({super.key});

  @override
  State<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends State<VisitsScreen> {
  /// The selected filter. null means "All".
  VisitStatus? _filter;

  /// The chips shown at the top, in order. (null = "All")
  static const _filters = <VisitStatus?>[
    null,
    VisitStatus.pending,
    VisitStatus.approved,
    VisitStatus.correction,
  ];

  void _openVisit(Visit visit) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => VisitDetailScreen(visitId: visit.id)),
    );
  }

  void _newVisit() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const NewVisitScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final store = VisitStore.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Field visits',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        // "bottom" of an AppBar is a good place for a filter row
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: _FilterBar(
            filters: _filters,
            selected: _filter,
            onSelected: (f) => setState(() => _filter = f),
          ),
        ),
      ),

      // Spinner / error / the list. Rebuilds whenever the shared visit list
      // changes (new or edited visit). Pull down to reload.
      body: ResourceView(
        resource: store.visits,
        builder: (context, allVisits) => RefreshIndicator(
          onRefresh: () => refreshAll(context, [store.visits]),
          child: _buildList(allVisits),
        ),
      ),

      // The orange "+ New visit" button floating above the list
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newVisit,
        backgroundColor: AppColors.accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text(
          'New visit',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildList(List<Visit> allVisits) {
    // Recalculated on every build: when _filter changes, setState()
    // triggers build() again and this list updates automatically.
    final visits = _filter == null
        ? allVisits
        : allVisits.where((v) => v.status == _filter).toList();

    // ListView.builder only builds the cards that are visible on screen,
    // so it stays fast even with hundreds of visits.
    return visits.isEmpty
        ? ListView(
            // a list, so pulling down still works when it is empty
            children: const [
              SizedBox(height: 120),
              Text(
                'No visits here',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          )
        : ListView.builder(
            // extra bottom padding so the last card isn't hidden by the button
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: visits.length + 1, // +1 for the "THIS WEEK" header
            itemBuilder: (context, index) {
              if (index == 0) return const _SectionHeader('THIS WEEK');
              final visit = visits[index - 1];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _VisitCard(visit: visit, onTap: () => _openVisit(visit)),
              );
            },
          );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.filters,
    required this.selected,
    required this.onSelected,
  });

  final List<VisitStatus?> filters;
  final VisitStatus? selected;
  final ValueChanged<VisitStatus?> onSelected;

  @override
  Widget build(BuildContext context) {
    // Horizontal scrolling row, so it still works on narrow phones.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: [
          for (final f in filters)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterPill(
                label: f?.label ?? 'All', // "??" = use 'All' when f is null
                selected: f == selected,
                onTap: () => onSelected(f),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.visit, required this.onTap});

  final Visit visit;
  final VoidCallback onTap;

  /// Third part of the grey line, e.g. "2 photos", "Order ₹18,400",
  /// "Follow-up", or the rejection reason.
  String get _detail {
    if (visit.status == VisitStatus.rejected && visit.teamLeadComment != null) {
      return visit.teamLeadComment!;
    }
    // Approved visits show the business result; others show the evidence.
    if (visit.status == VisitStatus.approved) {
      return visit.orderValue != null
          ? 'Order ${formatRupees(visit.orderValue!)}'
          : visit.purpose;
    }
    return '${visit.photoCount} photo${visit.photoCount == 1 ? '' : 's'}';
  }

  @override
  Widget build(BuildContext context) {
    // Rejected cards don't show the outlet type, matching the design.
    final parts = [
      formatWhen(visit.createdAt),
      if (visit.status != VisitStatus.rejected) visit.outletType,
      _detail,
    ];

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      visit.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis, // "..." if too long
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusChip.forVisit(visit.status),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                parts.join(' · '),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
