import 'package:flutter/services.dart'; // for FilteringTextInputFormatter
import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../models/visit.dart';
import '../services/device_service.dart';
import '../services/visit_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/photo_tile.dart';

/// New field visit form (PDF page 5). Also used for "Fix & resubmit":
/// pass an existing visit as [editing] and the form opens pre-filled.
class NewVisitScreen extends StatefulWidget {
  const NewVisitScreen({super.key, this.editing});

  final Visit? editing; // null = creating a brand-new visit

  @override
  State<NewVisitScreen> createState() => _NewVisitScreenState();
}

class _NewVisitScreenState extends State<NewVisitScreen> with LocationLoader {
  // A GlobalKey lets us call validate() on the whole Form at once.
  final _formKey = GlobalKey<FormState>();

  // Controllers hold the text typed in each field.
  final _nameCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _orderCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _outletType = outletTypes.first;
  String _purpose = visitPurposes.first;
  List<VisitPhoto> _photos = [];
  bool _showPhotoError = false;
  bool _saving = false; // waiting for the server

  // When the form was opened = the visit's auto-tagged time.
  final DateTime _openedAt = DateTime.now();

  static const _minPhotos = 1;
  static const _maxPhotos = 5;

  bool get _isEditing => widget.editing != null;

  /// An edited visit keeps the place where it happened. Only new visits, and
  /// drafts saved without a location, need a GPS reading.
  bool get _needsLocation => widget.editing?.location.isEmpty ?? true;

  /// initState runs once, when the screen is first created.
  /// Good place to fill the form when editing an existing visit.
  @override
  void initState() {
    super.initState();
    final v = widget.editing;
    if (v != null) {
      _nameCtrl.text = v.outletName;
      _contactCtrl.text = v.contactPerson;
      _orderCtrl.text = v.orderValue?.toString() ?? '';
      _notesCtrl.text = v.notes;
      if (outletTypes.contains(v.outletType)) {
        _outletType = v.outletType;
      }
      if (visitPurposes.contains(v.purpose)) {
        _purpose = v.purpose;
      }
      _photos = List.of(v.photos);
    }
    if (_needsLocation) loadLocation();
  }

  /// dispose runs when the screen closes. Controllers must be disposed
  /// to free memory.
  @override
  void dispose() {
    _nameCtrl.dispose();
    _contactCtrl.dispose();
    _orderCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    final bytes = await takePhoto(context);
    if (bytes == null || !mounted) return; // cancelled, or form closed
    setState(() {
      _photos.add(VisitPhoto(formatTime(DateTime.now()), bytes: bytes));
      _showPhotoError = false;
    });
  }

  void _removePhoto(int index) => setState(() => _photos.removeAt(index));

  /// What is typed in the form, ready to send.
  VisitInput _input({required bool submit}) => VisitInput(
    id: widget.editing?.id,
    submit: submit,
    outletName: _nameCtrl.text.trim(),
    outletType: _outletType,
    purpose: _purpose,
    contactPerson: _contactCtrl.text.trim(),
    notes: _notesCtrl.text.trim(),
    // Order value: empty text -> null, otherwise a number
    orderValue: int.tryParse(_orderCtrl.text),
    geo: geo,
    photos: List.of(_photos),
  );

  Future<void> _save({required bool submit}) async {
    if (_saving) return;
    if (submit) {
      // validate() runs every field's validator and shows red error text.
      final fieldsOk = _formKey.currentState!.validate();
      final photosOk = _photos.length >= _minPhotos;
      setState(() => _showPhotoError = !photosOk);
      if (!fieldsOk || !photosOk) return;
      if (_needsLocation && geo == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              locationError ?? 'Still finding your location. Please wait.',
            ),
          ),
        );
        return;
      }
    } else if (_nameCtrl.text.trim().isEmpty) {
      _formKey.currentState!.validate(); // drafts still need an outlet name
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final visit = await VisitStore.instance.save(_input(submit: submit));
      if (!mounted) return;
      // Close the form and show a message on the screen underneath.
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            submit ? 'Visit ${visit.id} sent to your Team Lead' : 'Draft saved',
          ),
        ),
      );
    } catch (e) {
      // Not saved: stay on the form so nothing typed is lost.
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // An "X" instead of a back arrow, like the design
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _isEditing ? 'Edit visit #${widget.editing!.id}' : 'New field visit',
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _AutoTagBanner(
              text: _needsLocation
                  ? (geo == null
                        ? locationError ?? 'Finding your location…'
                        : 'Auto-tagged: ${formatTime(_openedAt)} · '
                              '${geo!.place} (± ${geo!.accuracy} m)')
                  : 'Auto-tagged: '
                        '${formatWhen(widget.editing!.createdAt, withTime: true)} · '
                        '${widget.editing!.location}',
              onRetry: locationError == null ? null : loadLocation,
            ),
            const SizedBox(height: 16),

            const _Label('Customer / outlet name *'),
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                hintText: 'e.g. Sri Sai Traders',
              ),
              // A validator returns an error message, or null when the value is OK.
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Enter the outlet name'
                  : null,
            ),
            const SizedBox(height: 14),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Dropdown(
                    label: 'Outlet type',
                    value: _outletType,
                    options: outletTypes,
                    onChanged: (v) => setState(() => _outletType = v),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Dropdown(
                    label: 'Purpose',
                    value: _purpose,
                    options: visitPurposes,
                    onChanged: (v) => setState(() => _purpose = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Contact person'),
                      TextFormField(
                        controller: _contactCtrl,
                        textCapitalization: TextCapitalization.words,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Order value (₹)'),
                      TextFormField(
                        controller: _orderCtrl,
                        keyboardType:
                            TextInputType.number, // number keypad on phones
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        validator: (value) {
                          if (_purpose == 'Order booking' &&
                              (value == null || value.isEmpty)) {
                            return 'Required for orders';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            const _Label('Visit notes'),
            TextFormField(controller: _notesCtrl, minLines: 3, maxLines: 5),
            const SizedBox(height: 14),

            const _Label('Photos * (min 1, max 5)'),
            _PhotoGrid(
              photos: _photos,
              canAdd: _photos.length < _maxPhotos,
              onAdd: _addPhoto,
              onRemove: _removePhoto,
            ),
            if (_showPhotoError)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Add at least 1 photo',
                  style: TextStyle(color: AppColors.correction, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.cardBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _saving ? null : () => _save(submit: false),
                  child: const Text('Save draft'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  // Smaller text + padding so the label fits on one line
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: _saving ? null : () => _save(submit: true),
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Submit for approval', maxLines: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bar at the top: "Auto-tagged: 11:42 AM · KPHB Colony (± 8 m)".
/// Red with a Retry button when the location could not be found.
class _AutoTagBanner extends StatelessWidget {
  const _AutoTagBanner({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry; // only set after an error

  @override
  Widget build(BuildContext context) {
    final color = onRetry == null ? AppColors.approved : AppColors.correction;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.location_on_outlined, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontSize: 13)),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

/// Small grey label above a field.
class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      ),
    );
  }
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded:
              true, // lets long text shrink with "..." instead of overflowing
          dropdownColor: AppColors.card,
          items: [
            for (final o in options) DropdownMenuItem(value: o, child: Text(o)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}

class _PhotoGrid extends StatelessWidget {
  const _PhotoGrid({
    required this.photos,
    required this.canAdd,
    required this.onAdd,
    required this.onRemove,
  });

  final List<VisitPhoto> photos;
  final bool canAdd;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    // LayoutBuilder tells us how wide we are, so 3 tiles fit per row.
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final size = (constraints.maxWidth - gap * 2) / 3;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < photos.length; i++)
              SizedBox(
                width: size,
                child: PhotoTile(
                  photo: photos[i],
                  index: i,
                  onRemove: () => onRemove(i),
                ),
              ),
            if (canAdd)
              SizedBox(
                width: size,
                child: PhotoSlot(
                  label: 'Camera',
                  icon: Icons.photo_camera_outlined,
                  onTap: onAdd,
                ),
              ),
          ],
        );
      },
    );
  }
}
