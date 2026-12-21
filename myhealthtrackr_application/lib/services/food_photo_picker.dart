import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:myhealthtrackr/services/api_client.dart';

/// Takes or picks a photo of food or its label, ready to send to the API.
class FoodPhotoPicker {
  const FoodPhotoPicker();

  /// Matches the API's limit for a photo.
  static const int maxPhotoBytes = 4 * 1024 * 1024;

  /// The photo as a JPEG, or null when the user backed out. Throws an
  /// [ApiFailure] with a message to show when a photo can't be used.
  Future<Uint8List?> pick({required bool fromCamera}) async {
    final Uint8List? bytes;
    try {
      final file = await ImagePicker().pickImage(
        source: fromCamera ? ImageSource.camera : ImageSource.gallery,
        // Enough to read small print, and a few hundred KB to upload.
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      bytes = await file?.readAsBytes();
    } on PlatformException catch (error) {
      throw ApiFailure(
        error.code.contains('access_denied')
            ? 'Allow access in Settings to use a photo.'
            : fromCamera
            ? "Couldn't open the camera."
            : "Couldn't open your photos.",
      );
    }
    if (bytes != null && bytes.length > maxPhotoBytes) {
      throw const ApiFailure('That photo is too large. Try a smaller one.');
    }
    return bytes;
  }
}
