import 'dart:convert';
import 'dart:io';

import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:path_provider/path_provider.dart';

/// A copy of the user's data, saved as a JSON file ready to share.
class DataExport {
  const DataExport({required this.file, required this.recordCount});

  final File file;

  /// How many records (diary entries, weigh-ins, saved meals…) it holds.
  final int recordCount;
}

/// Downloads everything the API stores for the signed-in user.
class AccountDataService {
  const AccountDataService({
    ApiClient? apiClient,
    Future<Directory> Function()? directory,
  }) : _apiClient = apiClient ?? const ApiClient(),
       _directory = directory;

  final ApiClient _apiClient;
  final Future<Directory> Function()? _directory;

  Future<DataExport> exportToFile({
    required AuthSession session,
    DateTime? now,
  }) async {
    final json = await _apiClient.getJson(
      AppConfig.userExportUri(),
      session: session,
    );
    if (json == null) {
      throw const ApiFailure("Your data couldn't be downloaded. Try again.");
    }

    final directory = await (_directory ?? getTemporaryDirectory)();
    final file = File(
      '${directory.path}/${fileNameFor(now ?? DateTime.now())}',
    );
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(json),
      flush: true,
    );
    return DataExport(file: file, recordCount: countRecords(json));
  }

  /// e.g. "myhealthtrackr-data-2026-12-11.json".
  static String fileNameFor(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return 'myhealthtrackr-data-$year-$month-$day.json';
  }

  static int countRecords(Map<String, dynamic> export) {
    final data = export['data'];
    if (data is! Map) return 0;
    return data.values.whereType<List>().fold(
      0,
      (sum, rows) => sum + rows.length,
    );
  }
}
