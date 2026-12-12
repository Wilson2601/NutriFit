import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../app_keys.dart';
import 'api_service.dart';

/// Must match the number after "+" in pubspec.yaml (version: 1.0.0+N).
/// Increase both together every time a new APK is released.
const int kAppVersionCode = 2;

/// Asks the backend for the latest APK version and shows an update dialog if this build is older.
/// Does nothing on the web (the website is always the latest version) and never throws.
Future<void> checkForUpdate() async {
  if (kIsWeb) return;
  try {
    final res = await http
        .get(Uri.parse('${ApiService.baseUrl}/app/version'))
        .timeout(const Duration(seconds: 70));
    if (res.statusCode != 200) return;
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final latest = (data['latestVersionCode'] as num?)?.toInt() ?? 0;
    if (latest <= kAppVersionCode) return;
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final name = data['latestVersionName'] ?? '';
    final notes = data['notes'] ?? '';
    final url = data['apkUrl']?.toString() ?? '';
    await showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: const Text('Update available'),
        content: Text('NutriFit $name is ready.\n\n$notes\n\nTap Update, download the file and install it over the current app. Your data is kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Later')),
          ElevatedButton(
            onPressed: () async {
              if (url.isNotEmpty) {
                await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
              }
              if (c.mounted) Navigator.of(c).pop();
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  } catch (_) {
    // Update check is best effort only.
  }
}
