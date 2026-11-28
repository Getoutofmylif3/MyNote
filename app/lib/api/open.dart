import 'dart:async';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:lw_sysapi/lw_sysapi.dart' show SelectedFile, SystemFileDialogs;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';

Uri getConnectUri(String url, [String? type]) =>
    Uri.tryParse(url) ?? Uri(path: url);

String parseConnectUri(Uri uri) =>
    uri.queryParameters['url'] ?? uri.toString();

Future<(Uint8List, String, String)> readImportFile(SelectedFile file) async {
  final data = await file.readAsBytes();
  final fileName = file.name;
  final nameWithoutExtension = fileName.contains('.')
      ? fileName.substring(0, fileName.lastIndexOf('.'))
      : fileName;
  return (data, fileName.split('.').lastOrNull ?? '', nameWithoutExtension);
}

Future<(Uint8List?, String?, String?)> importFile(
  BuildContext context, [
  List<AssetFileType>? types,
]) async {
  final files = await importFiles(context, types: types, multiple: false);
  return files.firstOrNull ?? (null, null, null);
}

Future<List<(Uint8List, String, String)>> importFiles(
  BuildContext context, {
  List<AssetFileType>? types,
  bool multiple = true,
}) => importFilesWithExtensions(
  (types ?? AssetFileType.values).expand((e) => e.getFileExtensions()).toList(),
  multiple: multiple,
);

Future<List<SelectedFile>> pickImportFiles() => SystemFileDialogs.pickFiles(
  extensions: AssetFileType.values
      .expand((e) => e.getFileExtensions())
      .toList(),
);

Future<List<(Uint8List, String, String)>> importFilesWithExtensions(
  List<String> extensions, {
  bool multiple = true,
}) async {
  final result = await SystemFileDialogs.pickFiles(
    extensions: extensions,
    multiple: multiple,
  );
  final files = <(Uint8List, String, String)>[];
  for (final file in result) {
    files.add(await readImportFile(file));
  }
  return files;
}

Future<void> openFile(
  BuildContext context,
  bool replace,
  AssetLocation location, [
  Object? data,
]) {
  final fileType = location.fileType?.name;
  if (location.absolute) {
    final queryParams = {'path': location.path, 'type': ?fileType};
    if (replace) {
      GoRouter.of(context)
          .goNamed('native', queryParameters: queryParams, extra: data);
      return Future.value();
    }
    return GoRouter.of(context)
        .pushNamed('native', queryParameters: queryParams, extra: data);
  }
  if (location.isRemote) {
    final pathParams = {
      'remote': location.remote,
      'path': location.pathWithoutLeadingSlash,
    };
    final queryParams = <String, String>{'type': ?fileType};
    if (replace) {
      GoRouter.of(context).goNamed(
        'remote',
        pathParameters: pathParams,
        queryParameters: queryParams,
        extra: data,
      );
      return Future.value();
    } else {
      return GoRouter.of(context).pushNamed(
        'remote',
        pathParameters: pathParams,
        queryParameters: queryParams,
        extra: data,
      );
    }
  }
  final pathParams = {'path': location.pathWithoutLeadingSlash};
  final queryParams = <String, String>{'type': ?fileType};
  if (replace) {
    GoRouter.of(context).goNamed(
      'local',
      pathParameters: pathParams,
      queryParameters: queryParams,
      extra: data,
    );
    return Future.value();
  } else {
    return GoRouter.of(context).pushNamed(
      'local',
      pathParameters: pathParams,
      queryParameters: queryParams,
      extra: data,
    );
  }
}
