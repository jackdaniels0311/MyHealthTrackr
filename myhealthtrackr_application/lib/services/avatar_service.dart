import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';

/// The user's profile picture: a preset icon, an uploaded photo, or neither
/// (the app then shows the user's initials).
class ProfileAvatar {
  const ProfileAvatar({this.presetId, this.imageBytes, this.updatedAt});

  static const ProfileAvatar none = ProfileAvatar();

  final String? presetId;
  final Uint8List? imageBytes;
  final DateTime? updatedAt;

  bool get hasImage => imageBytes != null && imageBytes!.isNotEmpty;
  bool get isSet => hasImage || presetId != null;

  static ProfileAvatar fromJson(Map<String, dynamic>? json) {
    if (json == null) return none;
    final preset = json['preset']?.toString().trim();
    final encoded = json['image_base64']?.toString();
    Uint8List? bytes;
    if (encoded != null && encoded.isNotEmpty) {
      try {
        bytes = base64Decode(encoded);
      } on FormatException {
        bytes = null;
      }
    }
    return ProfileAvatar(
      presetId: preset == null || preset.isEmpty ? null : preset,
      imageBytes: bytes,
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
    );
  }
}

/// The last known profile picture, shared by Home and Profile so a change on
/// one shows on the other straight away.
class AvatarStore extends ValueNotifier<ProfileAvatar> {
  AvatarStore._() : super(ProfileAvatar.none);

  static final AvatarStore instance = AvatarStore._();

  int? _userId;

  /// The picture for [userId], or none if the store holds another user's.
  ProfileAvatar valueFor(int? userId) =>
      userId != null && userId == _userId ? value : ProfileAvatar.none;

  void set(int? userId, ProfileAvatar avatar) {
    _userId = userId;
    value = avatar;
  }
}

class AvatarService {
  const AvatarService({ApiClient? apiClient})
    : _apiClient = apiClient ?? const ApiClient();

  /// Matches the API's limit for an uploaded photo.
  static const int maxImageBytes = 512 * 1024;

  final ApiClient _apiClient;

  Future<ProfileAvatar> fetchAvatar({required AuthSession session}) async {
    final json = await _apiClient.getJson(
      AppConfig.userAvatarUri(),
      session: session,
    );
    return _remember(session, ProfileAvatar.fromJson(json));
  }

  Future<ProfileAvatar> setPreset({
    required AuthSession session,
    required String presetId,
  }) async {
    final json = await _apiClient.putJson(
      AppConfig.userAvatarUri(),
      session: session,
      body: {'preset': presetId},
    );
    return _remember(session, ProfileAvatar.fromJson(json));
  }

  Future<ProfileAvatar> setImage({
    required AuthSession session,
    required Uint8List imageBytes,
  }) async {
    if (imageBytes.length > maxImageBytes) {
      throw const ApiFailure(
        'That photo is too large. Pick a smaller one.',
        statusCode: 413,
      );
    }
    final json = await _apiClient.putJson(
      AppConfig.userAvatarUri(),
      session: session,
      body: {'image_base64': base64Encode(imageBytes)},
    );
    return _remember(session, ProfileAvatar.fromJson(json));
  }

  Future<void> clear({required AuthSession session}) async {
    await _apiClient.delete(AppConfig.userAvatarUri(), session: session);
    _remember(session, ProfileAvatar.none);
  }

  ProfileAvatar _remember(AuthSession session, ProfileAvatar avatar) {
    AvatarStore.instance.set(session.userId, avatar);
    return avatar;
  }
}
