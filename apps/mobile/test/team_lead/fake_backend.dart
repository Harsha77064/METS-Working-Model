import 'dart:convert';

import 'package:fieldforce/team_lead/api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A recorded request: method, path, query, JSON body or multipart text.
class Sent {
  Sent(this.method, this.path, this.query, this.body);
  final String method, path;
  final Map<String, String> query;
  final String body;
  Map<String, dynamic> get json => jsonDecode(body) as Map<String, dynamic>;
}

typedef Handler = Object? Function(Sent request);

/// In-memory stand-in for the METS API with the same JSON shapes.
class FakeBackend {
  FakeBackend() {
    routes.addAll({
      'GET /auth/me': (_) => me,
      'GET /dashboard/team-lead': (_) => dashboard,
      'GET /teams/1/members': (_) => {'items': members, 'headcount': 2},
      'GET /targets/achievement': (_) => achievement,
      'GET /visits': (r) => r.query['scope'] == 'mine' ? myVisits : visits,
      'GET /reports/performance': (_) => performance,
      'GET /attendance/active': (_) => {'shift': activeShift},
      'GET /attendance/my-history': (_) => {'items': history},
      'GET /attendance/team': (_) => {'items': <Object>[]},
      'POST /approvals/FV-1/approve': (r) =>
          visits[0] = {...visits[0], 'status': 'approved', 'version': 2},
      'POST /payroll/recommendations': (r) {
        final body = r.json;
        performance['items'][0]['recommendation'] = {
          'id': 9,
          'choice': body['choice'],
          'remarks': body['remarks'],
        };
        return {'id': 9};
      },
    });
  }

  final routes = <String, Handler>{};
  final sent = <Sent>[];
  final failures = <String, (int, Map<String, Object?>)>{};
  Map<String, dynamic>? activeShift;
  List<Map<String, dynamic>> history = [];
  List<Map<String, dynamic>> myVisits = [];

  Api api({TokenStore? tokens}) => Api(
    baseUrl: 'http://test/api/v1',
    tokens:
        tokens ??
        (MemoryTokenStore()
          ..access = 'access'
          ..refresh = 'refresh'),
    client: MockClient(_handle),
  );

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    final sentReq = Sent(
      request.method,
      path,
      request.url.queryParameters,
      utf8.decode(request.bodyBytes, allowMalformed: true),
    );
    sent.add(sentReq);
    final key = '${request.method} $path';
    if (failures.remove(key) case (final status, final body)?) {
      return http.Response(jsonEncode(body), status);
    }
    final handler = routes[key];
    if (handler == null) {
      return http.Response(jsonEncode({'detail': 'No route $key'}), 404);
    }
    return http.Response(
      jsonEncode(handler(sentReq)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  Iterable<Sent> calls(String method, String path) =>
      sent.where((s) => s.method == method && s.path == path);

  final me = {
    'id': 2,
    'name': 'Priya Sharma',
    'display_name': 'Priya Sharma',
    'team_lead_code': 'TL-2041',
    'territory': 'Hyderabad West',
    'mobile': '+91 98XXX XX041',
    'teams': [
      {'id': 1, 'name': 'Hyderabad West', 'headcount': 2},
    ],
  };

  final dashboard = {
    'date': '2026-12-17',
    'headcount': 2,
    'attendance': {'present': 1, 'not_in': 1},
    'visits': {'scheduled': 12, 'completed': 3, 'approved': 1},
  };

  final members = [
    {
      'id': 3,
      'code': 'BDE-10427',
      'name': 'Ravi Kumar',
      'territory': 'Kukatpally',
      'attendance_status': 'present',
      'check_in_at': '2026-12-17T03:52:00Z',
      'visits': {'submitted': 2, 'approved': 1},
      'latest_location': {
        'latitude': 17.49,
        'longitude': 78.39,
        'accuracy_m': 8,
        'captured_at': '2026-12-17T06:00:00Z',
        'freshness': 'live',
      },
    },
    {
      'id': 4,
      'code': 'EMP-1001',
      'name': 'Anita Sharma',
      'territory': 'KPHB',
      'attendance_status': 'not_in',
      'check_in_at': null,
      'visits': {'submitted': 0, 'approved': 0},
      'latest_location': null,
    },
  ];

  final achievement = {
    'period': '2026-12',
    'team': [
      {
        'metric': 'sales',
        'label': 'Sales value',
        'unit': 'INR',
        'achieved': 345500,
        'target': 900000,
      },
      {
        'metric': 'eligible_visits',
        'label': 'Field visits',
        'unit': 'visits',
        'achieved': 79,
        'target': 135,
      },
    ],
    'employees': [
      {
        'employee': {'id': 3, 'code': 'BDE-10427', 'name': 'Ravi Kumar'},
        'targets': [
          {
            'metric': 'sales',
            'label': 'Sales value',
            'unit': 'INR',
            'is_money': true,
            'achieved': 103000,
            'target': 300000,
          },
        ],
      },
    ],
  };

  final visits = <Map<String, dynamic>>[
    {
      'id': 'FV-1',
      'outlet_name': 'Om Sai Stores',
      'area': 'Kondapur',
      'outlet_type': 'Retailer',
      'purpose': 'Order booking',
      'status': 'pending',
      'created_at': '2026-12-17T06:10:00Z',
      'submitted_at': '2026-12-17T06:16:00Z',
      'geo': {
        'latitude': 17.46,
        'longitude': 78.36,
        'accuracy_m': 8,
        'time': '2026-12-17T06:10:00Z',
      },
      'notes': 'Confirmed the next delivery.',
      'photos': [
        {
          'id': 1,
          'url': 'http://test/files/visit-photo/1',
          'label': 'Shop front',
        },
      ],
      'history': [
        {
          'title': 'Submitted for approval',
          'by': 'Ravi Kumar',
          'time': '2026-12-17T06:16:00Z',
          'status': 'pending',
        },
      ],
      'employee': {'id': 3, 'code': 'BDE-10427', 'name': 'Ravi Kumar'},
      'flags': <Object>[],
      'version': 1,
      'allowed_actions': [
        'approve',
        'request-correction',
        'reject',
        'escalate',
      ],
    },
    {
      'id': 'FV-2',
      'outlet_name': 'New Bharat Traders',
      'status': 'pending',
      'created_at': '2026-12-17T05:22:00Z',
      'photos': <Object>[],
      'history': <Object>[],
      'employee': {'id': 3, 'code': 'BDE-10427', 'name': 'Ravi Kumar'},
      'flags': [
        {'code': 'low_gps_accuracy', 'message': 'GPS accuracy was low'},
      ],
      'version': 3,
      'allowed_actions': ['request-correction', 'reject', 'escalate'],
    },
  ];

  final performance = <String, dynamic>{
    'period': '2026-11',
    'items': [
      {
        'employee': {'id': 3, 'code': 'BDE-10427', 'name': 'Ravi Kumar'},
        'period': '2026-11',
        'attendance': {
          'paid_days': 25,
          'scheduled_days': 25,
          'present': 22,
          'late': 3,
          'leave': 0,
          'absent': 0,
        },
        'targets': <Object>[],
        'achievement_pct': 88.6,
        'visits': {'approved': 40, 'rejected': 2},
        'recommendation': null,
      },
    ],
  };
}
