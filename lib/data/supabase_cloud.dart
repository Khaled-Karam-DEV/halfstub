import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud.dart';

/// A real server. A phone gets an account without a name; the door code makes it useful.
class SupabaseCloud implements Cloud {
  SupabaseCloud(this.client);
  final SupabaseClient client;
  Future<void>? _in;

  static const _patience = Duration(seconds: 12);

  @override
  Future<Object?> ask(String function, Map<String, Object?> args) async {
    if (client.auth.currentSession == null) {
      // Two questions at once must not make two accounts.
      try {
        await (_in ??= client.auth.signInAnonymously().timeout(_patience));
      } finally {
        _in = null;
      }
    }
    Future<Object?> call() => client.rpc<Object?>(function, params: args).timeout(_patience);
    try {
      return await call();
    } on PostgrestException catch (e) {
      // Too old, says the server. This phone's clock is slow, so it did not see that itself.
      if (e.code != 'PGRST303') rethrow;
      // Two questions at once: the client renews it once for both.
      await client.auth.refreshSession().timeout(_patience);
      return call();
    }
  }
}

/// Both settings, or none. With only half of them a real venue would see invented guests.
({String url, String key})? serverSettings(String url, String key) {
  final u = url.trim(), k = key.trim();
  if (u.isEmpty && k.isEmpty) return null;
  final at = Uri.tryParse(u);
  if (k.isEmpty || at == null || !at.hasAuthority || !{'https', 'http'}.contains(at.scheme)) {
    throw const FormatException('SUPABASE_URL and SUPABASE_KEY belong together. One is missing or wrong.');
  }
  if (k.startsWith('sb_secret_') || (_role(k) ?? 'anon') != 'anon') {
    throw const FormatException('SUPABASE_KEY is a secret key. The app needs the publishable one.');
  }
  return (url: u, key: k);
}

/// Older keys are three parts with dots between them, and the role is written inside the second. Null for a new key.
String? _role(String key) {
  final parts = key.split('.');
  if (parts.length != 3) return null;
  try {
    final inside = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    return inside is Map ? '${inside['role']}' : 'unknown';
  } on FormatException {
    return 'unknown';
  }
}
