import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Uploads [bytes] to a Supabase Storage [bucket] in chunks, so the real
/// upload progress (0..1) can be shown. Storage policies decide who may write
/// where; a refusal is reported as a readable error.
Future<void> uploadWithProgress(
  SupabaseClient db, {
  required String bucket,
  required String path,
  required Uint8List bytes,
  required String mime,
  required void Function(double? progress) onProgress,
}) async {
  final token = db.auth.currentSession?.accessToken;
  if (token == null) throw StateError('Please sign in again.');
  final uri = Uri.parse('${db.storage.url}/object/$bucket/$path');
  final req = http.StreamedRequest('POST', uri)
    ..headers.addAll({
      if (db.storage.headers['apikey'] != null) 'apikey': db.storage.headers['apikey']!,
      'Authorization': 'Bearer $token',
      'Content-Type': mime,
      'x-upsert': 'false',
      'cache-control': 'max-age=3600',
    })
    ..contentLength = bytes.length;
  onProgress(0);
  final client = http.Client();
  try {
    final responseFuture = client.send(req);
    const chunk = 64 * 1024;
    for (var offset = 0; offset < bytes.length; offset += chunk) {
      final end = offset + chunk > bytes.length ? bytes.length : offset + chunk;
      req.sink.add(bytes.sublist(offset, end));
      onProgress(end / bytes.length);
      await Future<void>.delayed(Duration.zero);
    }
    await req.sink.close();
    final res = await responseFuture;
    final body = await res.stream.bytesToString();
    if (res.statusCode >= 300) {
      debugPrint('[Kivora] upload to $bucket failed: ${res.statusCode} $body');
      if (res.statusCode == 413) throw StateError('Files must be 25 MB or smaller.');
      if (res.statusCode == 403 || res.statusCode == 401) {
        throw StateError('You cannot send files here right now (the chat may be locked).');
      }
      throw StateError('The file could not be uploaded. Please try again.');
    }
  } on StateError {
    rethrow;
  } catch (e) {
    debugPrint('[Kivora] upload error: $e');
    throw StateError('The file could not be uploaded. Check your connection and try again.');
  } finally {
    client.close();
    onProgress(null);
  }
}
