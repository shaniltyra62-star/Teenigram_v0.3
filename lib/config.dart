import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const kSupabaseUrl = 'https://astqkrhebkiihrtpvqle.supabase.co';
// Publishable keys are designed to ship inside client apps.
const kSupabaseKey = 'sb_publishable_sNOUGD3u7AqqPBXlfsPVFQ_hdZ9XV4v';
const kRedirect = 'io.teenigram.app://login-callback/';

SupabaseClient get supa => Supabase.instance.client;

String hhmm(String iso) {
  final d = DateTime.parse(iso).toLocal();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Uploads a picked image to a Supabase Storage bucket and returns its public URL.
Future<String> uploadImage(String bucket, XFile f) async {
  final bytes = await f.readAsBytes();
  var ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : 'jpg';
  if (ext.length > 5) ext = 'jpg';
  final mime = ext == 'jpg' ? 'jpeg' : ext;
  final path =
      '${supa.auth.currentUser!.id}/${DateTime.now().millisecondsSinceEpoch}.$ext';
  await supa.storage
      .from(bucket)
      .uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: 'image/$mime'),
      );
  return supa.storage.from(bucket).getPublicUrl(path);
}
