import 'dart:typed_data';

import '../data/json.dart';
import 'geo_tag.dart';

/// The approval state of a field visit. An enum is a fixed list of choices,
/// so you can never accidentally write "aproved" with a typo.
enum VisitStatus {
  draft('Draft'),
  pending('Pending'),
  approved('Approved'),
  correction('Correction'),
  rejected('Rejected');

  const VisitStatus(this.label);

  /// Text shown on the status chip.
  final String label;
}

/// Choices on the New visit form. Fixed in the app until the backend team
/// says where the real lists come from.
const outletTypes = ['Retailer', 'Distributor', 'Wholesaler'];
const visitPurposes = [
  'Order booking',
  'Follow-up',
  'New outlet',
  'Collection',
];

/// One step in a visit's approval history ("Submitted for approval" ...).
class VisitEvent {
  const VisitEvent({
    required this.title,
    required this.by,
    required this.time,
    this.status,
    this.note,
  });

  final String title; // "Correction requested"
  final String by; // "Priya Sharma" or "You"
  final DateTime time;
  final VisitStatus? status; // decides the dot color (null = grey)
  final String? note; // e.g. "GPS verified"

  factory VisitEvent.fromJson(JsonMap json) => VisitEvent(
    title: json.text('title'),
    by: json.text('by'),
    time: json.time('time'),
    status: json.raw['status'] == null
        ? null
        : json.choice('status', VisitStatus.values),
    note: json.nullableText('note'),
  );
}

/// One photo of a visit: a photo just taken ([bytes]), one stored on the
/// server ([url]), or a sample photo with neither.
class VisitPhoto {
  const VisitPhoto(this.label, {this.bytes, this.url});

  final String label;
  final Uint8List? bytes;
  final String? url;

  /// The server may send a link, or {"url": "...", "label": "Shop front"}.
  factory VisitPhoto.fromJson(Object? json) {
    if (json is String) return VisitPhoto('', url: json);
    final photo = asObject(json);
    return VisitPhoto(photo.optionalText('label'), url: photo.text('url'));
  }
}

/// One field visit to a shop / distributor.
class Visit {
  const Visit({
    required this.id,
    required this.outletName,
    required this.area,
    required this.outletType,
    required this.status,
    required this.createdAt,
    this.location = '',
    this.geo,
    this.purpose = 'Order booking',
    this.contactPerson = '',
    this.notes = '',
    this.teamLeadComment,
    this.photos = const [],
    this.orderValue,
    this.history = const [],
  });

  final String id; // e.g. "FV-2291", given by the server
  final String outletName; // e.g. "Sri Sai Traders"
  final String area; // e.g. "Kukatpally"
  final String outletType; // Retailer / Distributor
  final VisitStatus status;
  final DateTime createdAt;
  final String location; // e.g. "KPHB Colony, Kukatpally" (from GPS)
  final GeoTag? geo; // the exact GPS reading
  final String purpose; // Order booking / Follow-up / New outlet ...
  final String contactPerson;
  final String notes;
  final String? teamLeadComment; // the "?" means this can be null (no comment)
  final List<VisitPhoto> photos;
  final int? orderValue; // in rupees
  final List<VisitEvent> history; // newest first

  /// "Sri Sai Traders, Kukatpally". A draft may have no area yet.
  String get title => area.isEmpty ? outletName : '$outletName, $area';

  int get photoCount => photos.length;

  /// True when the Team Lead wants something fixed.
  bool get needsAttention => status == VisitStatus.correction;

  /// Only drafts and visits sent back for correction can be edited.
  /// Approved visits are read-only (as the design says).
  bool get isEditable =>
      status == VisitStatus.draft || status == VisitStatus.correction;

  /// Returns a copy with some fields changed. Objects here are immutable
  /// (all fields are final), so "editing" a visit = making a changed copy.
  Visit copyWith({
    String? outletName,
    String? area,
    String? location,
    GeoTag? geo,
    String? outletType,
    VisitStatus? status,
    String? purpose,
    String? contactPerson,
    String? notes,
    String? teamLeadComment,
    bool clearComment = false,
    List<VisitPhoto>? photos,
    int? orderValue,
    bool clearOrderValue = false,
    List<VisitEvent>? history,
  }) {
    return Visit(
      id: id,
      outletName: outletName ?? this.outletName,
      area: area ?? this.area,
      outletType: outletType ?? this.outletType,
      status: status ?? this.status,
      createdAt: createdAt,
      location: location ?? this.location,
      geo: geo ?? this.geo,
      purpose: purpose ?? this.purpose,
      contactPerson: contactPerson ?? this.contactPerson,
      notes: notes ?? this.notes,
      teamLeadComment: clearComment
          ? null
          : (teamLeadComment ?? this.teamLeadComment),
      photos: photos ?? this.photos,
      orderValue: clearOrderValue ? null : (orderValue ?? this.orderValue),
      history: history ?? this.history,
    );
  }

  factory Visit.fromJson(JsonMap json) {
    final geo = json.nullableObject('geo');
    return Visit(
      id: json.text('id'),
      outletName: json.text('outlet_name'),
      area: json.optionalText('area'),
      outletType: json.text('outlet_type'),
      status: json.choice('status', VisitStatus.values),
      createdAt: json.time('created_at'),
      location: json.optionalText('location'),
      geo: geo == null ? null : GeoTag.fromJson(geo),
      purpose: json.optionalText('purpose', 'Order booking'),
      contactPerson: json.optionalText('contact_person'),
      notes: json.optionalText('notes'),
      teamLeadComment: json.nullableText('team_lead_comment'),
      photos: [for (final p in json.list('photos')) VisitPhoto.fromJson(p)],
      orderValue: json.nullableNumber('order_value'),
      history: readList(json.list('history'), VisitEvent.fromJson),
    );
  }
}

/// What the app sends when a visit is saved or submitted. The server
/// answers with the whole Visit: its number, history and photo links.
class VisitInput {
  const VisitInput({
    this.id,
    required this.submit,
    required this.outletName,
    required this.outletType,
    required this.purpose,
    this.contactPerson = '',
    this.notes = '',
    this.orderValue,
    this.geo,
    this.photos = const [],
  });

  final String? id; // null = a new visit, otherwise the visit being edited
  final bool submit; // true = send to the Team Lead, false = save as draft
  final String outletName;
  final String outletType;
  final String purpose;
  final String contactPerson;
  final String notes;
  final int? orderValue;
  final GeoTag? geo; // null = no new reading (an edit keeps the old place)
  final List<VisitPhoto> photos;

  /// Photos taken now, to be uploaded as files.
  List<Uint8List> get newPhotos => [
    for (final p in photos)
      if (p.bytes != null) p.bytes!,
  ];

  /// Everything except the new photo files.
  Map<String, dynamic> toJson() => {
    'outlet_name': outletName,
    'outlet_type': outletType,
    'purpose': purpose,
    'contact_person': contactPerson,
    'notes': notes,
    'order_value': orderValue,
    'geo': geo?.toJson(),
    'submit': submit,
    // Photos already on the server that the employee kept
    'keep_photos': [
      for (final p in photos)
        if (p.url != null) p.url,
    ],
  };
}
