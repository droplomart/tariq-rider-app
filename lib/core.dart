import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

// ================= Helpers =================

double toD(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

int toI(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

String toS(dynamic v) => v == null ? '' : v.toString();

Map<String, dynamic> toMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<dynamic> toList(dynamic v) => v is List ? v : <dynamic>[];

String currency = 'AED';
String money(num v) => '$currency ${v.toStringAsFixed(2)}';

String fmtDate(String s) {
  final d = DateTime.tryParse(s.replaceFirst(' ', 'T'));
  if (d == null) return s;
  const m = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final ap = d.hour < 12 ? 'AM' : 'PM';
  return '${d.day} ${m[d.month - 1]}, $h:${d.minute.toString().padLeft(2, '0')} $ap';
}

final navigatorKey = GlobalKey<NavigatorState>();

void showMsg(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

Future<void> openUrl(BuildContext context, String url) async {
  bool ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) showMsg(context, 'Could not open');
}

String digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

Color statusColor(String s) {
  switch (s) {
    case 'assigned':
      return Colors.orange;
    case 'picked':
      return Colors.purple;
    case 'on_the_way':
      return Colors.blue;
    case 'delivered':
      return Colors.green;
    case 'cancelled':
      return Colors.red;
  }
  return Colors.grey;
}

class StatusPill extends StatelessWidget {
  final String status;
  final String text;
  const StatusPill({super.key, required this.status, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
          color: c.withAlpha(30), borderRadius: BorderRadius.circular(20)),
      child: Text(text,
          style: TextStyle(color: c, fontWeight: FontWeight.bold, fontSize: 12)),
    );
  }
}

// ================= API =================

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class Api {
  static const String baseUrl = 'https://grocery.droplomart.com/api';

  static String? token;
  static void Function()? onUnauthorized;

  static Future<void> loadToken() async {
    final p = await SharedPreferences.getInstance();
    token = p.getString('rider_token');
  }

  static Future<void> saveToken(String? t) async {
    token = t;
    final p = await SharedPreferences.getInstance();
    if (t == null) {
      await p.remove('rider_token');
    } else {
      await p.setString('rider_token', t);
    }
  }

  static Map<String, String> _headers() => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  /// GET rider.php?action=...
  static Future<dynamic> get(String action,
      [Map<String, dynamic> query = const {}]) {
    final params = <String, String>{'action': action};
    query.forEach((k, v) {
      if (v != null) params[k] = v.toString();
    });
    if (token != null) params['token'] = token!;
    final uri =
        Uri.parse('$baseUrl/rider.php').replace(queryParameters: params);
    return _send(() => http.get(uri, headers: _headers()));
  }

  /// POST rider.php?action=...
  static Future<dynamic> post(String action,
      [Map<String, dynamic> body = const {}]) {
    final uri = Uri.parse('$baseUrl/rider.php')
        .replace(queryParameters: {'action': action});
    final data = <String, dynamic>{...body};
    if (token != null) data['token'] = token;
    return _send(
        () => http.post(uri, headers: _headers(), body: jsonEncode(data)));
  }

  static Future<dynamic> _send(Future<http.Response> Function() fn) async {
    http.Response res;
    try {
      res = await fn().timeout(const Duration(seconds: 25));
    } on SocketException {
      throw ApiException('No internet connection');
    } on TimeoutException {
      throw ApiException('Server is taking too long. Please try again.');
    } on http.ClientException {
      throw ApiException('No internet connection');
    }

    Map<String, dynamic> j;
    try {
      j = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {
      throw ApiException('Server error (${res.statusCode})');
    }

    if (res.statusCode == 401 || res.statusCode == 403) {
      if (token != null) {
        await saveToken(null);
        onUnauthorized?.call();
      }
    }
    if (j['status'] == true) return j['data'];
    throw ApiException((j['message'] ?? 'Something went wrong').toString());
  }
}
