import 'package:material_ui/material_ui.dart';

import '../models/visit.dart';
import '../services/session_store.dart';
import '../services/visit_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/photo_tile.dart';
import '../widgets/status_chip.dart';
import 'new_visit_screen.dart';

/// Visit detail (PDF page 7): photos, Team Lead comment, approval history,
/// and "Fix & resubmit" when a correction was requested.
///
/// We pass only the visit's id and look it up in VisitStore, so after
/// "Fix & resubmit" this screen shows the updated visit automatically.
class VisitDetailScreen extends StatelessWidget {
  const VisitDetailScreen({super.key, required this.visitId});

  final String visitId;

  @override
  Widget build(BuildContext context) {
    // ListenableBuilder rebuilds its builder() whenever the store changes.
    return ListenableBuilder(
      listenable: VisitStore.instance.visits,
      builder: (context, _) {
        final visit = VisitStore.instance.byId(visitId);
        if (visit == null) {
          return const Scaffold(body: Center(child: Text('Visit not found')));
        }
        return _DetailView(visit: visit);
      },
    );
  }
}

class _DetailView extends StatelessWidget {
  const _DetailView({required this.visit});

  final Visit visit;

  Future<void> _fixAndResubmit(BuildContext context) async {
    // Navigator.push opens a new screen on top of this one.
    // "await" waits until that screen is closed.
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => NewVisitScreen(editing: visit)));
  }

  @override
  Widget build(BuildContext context) {
    final showComment =
        visit.teamLeadComment != null &&
        (visit.status == VisitStatus.correction ||
            visit.status == VisitStatus.rejected);

    return Scaffold(
      // AppBar automatically shows a back arrow because we were "pushed"
      appBar: AppBar(title: Text('Visit #${visit.id}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SummaryCard(visit: visit),
          if (showComment) ...[
            const SizedBox(height: 12),
            _CommentBox(comment: visit.teamLeadComment!),
          ],
          const SizedBox(height: 12),
          _HistoryCard(history: visit.history),
          const SizedBox(height: 12),
          const Row(
            children: [
              Icon(
                Icons.lock_outline,
                size: 14,
                color: AppColors.textSecondary,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Only your Team Lead can approve. Approved visits are read-only.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      // The big button at the bottom only appears when editing is allowed.
      bottomNavigationBar: visit.isEditable
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: () => _fixAndResubmit(context),
                  child: Text(
                    visit.status == VisitStatus.draft
                        ? 'Continue editing'
                        : 'Fix & resubmit',
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.visit});

  final Visit visit;

  @override
  Widget build(BuildContext context) {
    final line1 = [
      visit.outletType,
      visit.purpose,
      if (visit.orderValue != null) formatRupees(visit.orderValue!),
    ].join(' · ');
    final line2 = [
      formatWhen(visit.createdAt),
      if (visit.location.isNotEmpty) visit.location,
    ].join(' · ');

    // Show up to 3 boxes: the photos, plus a red "Needed" box when
    // the Team Lead asked for another photo.
    final needsPhoto = visit.status == VisitStatus.correction;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    visit.outletName,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                StatusChip.forVisit(
                  visit.status,
                  label: visit.status == VisitStatus.correction
                      ? 'Correction requested'
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              line1,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              line2,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            if (visit.contactPerson.isNotEmpty || visit.notes.isNotEmpty) ...[
              const SizedBox(height: 10),
              if (visit.contactPerson.isNotEmpty)
                Text(
                  'Contact: ${visit.contactPerson}',
                  style: const TextStyle(fontSize: 13),
                ),
              if (visit.notes.isNotEmpty)
                Text(visit.notes, style: const TextStyle(fontSize: 13)),
            ],
            const SizedBox(height: 12),
            // Wrap = like a Row, but moves items to the next line when full
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = 8.0;
                final tileWidth =
                    (constraints.maxWidth - gap * 2) / 3; // 3 per row
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (var i = 0; i < visit.photos.length; i++)
                      SizedBox(
                        width: tileWidth,
                        child: PhotoTile(photo: visit.photos[i], index: i),
                      ),
                    if (needsPhoto)
                      SizedBox(
                        width: tileWidth,
                        child: const PhotoSlot(
                          label: 'Needed',
                          color: AppColors.correction,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CommentBox extends StatelessWidget {
  const _CommentBox({required this.comment});

  final String comment;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.correction.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Comment from ${SessionStore.instance.current.teamLead} (Team Lead)',
            style: const TextStyle(
              color: AppColors.correction,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(comment),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.history});

  final List<VisitEvent> history;

  Color _dotColor(VisitStatus? status) => switch (status) {
    VisitStatus.correction => AppColors.correction,
    VisitStatus.pending => AppColors.pending,
    VisitStatus.approved => AppColors.approved,
    VisitStatus.rejected => AppColors.rejected,
    _ => AppColors.textSecondary, // "_" = anything else (null, draft)
  };

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Approval history',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (history.isEmpty)
              const Text(
                'Not submitted yet',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            for (final e in history)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: CircleAvatar(
                        radius: 5,
                        backgroundColor: _dotColor(e.status),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            [
                              e.by,
                              formatWhen(e.time, withTime: true),
                              if (e.note != null) e.note!,
                            ].join(' · '),
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
